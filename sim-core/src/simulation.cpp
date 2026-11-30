#include "arena/simulation.h"

#include "arena/rng.h"

#include <box2d/box2d.h>
#include <box2d/math_functions.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>

// Determinism rules for this file:
//  - no libm trig (sin/cos/atan2 differ between platforms): use b2ComputeCosSin / b2Atan2
//  - sqrt is fine (IEEE exact)
//  - every loop walks competitors/obstacles in index order
//  - randomness only from Pcg32 streams derived from the match seed
//  - built with -ffp-contract=off everywhere (see CMakeLists.txt / SConstruct)

namespace arena {
namespace {

constexpr intptr_t kObstacleTag = intptr_t(1) << 20;

float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
float vlen(b2Vec2 v) { return std::sqrt(v.x * v.x + v.y * v.y); }
b2Vec2 vadd(b2Vec2 a, b2Vec2 b) { return {a.x + b.x, a.y + b.y}; }
b2Vec2 vsub(b2Vec2 a, b2Vec2 b) { return {a.x - b.x, a.y - b.y}; }
b2Vec2 vmul(b2Vec2 a, float s) { return {a.x * s, a.y * s}; }
b2Vec2 vnorm(b2Vec2 v) {
	float l = vlen(v);
	return l > 1e-6f ? vmul(v, 1.0f / l) : b2Vec2{0.0f, 0.0f};
}
b2Vec2 vclamp(b2Vec2 v, float maxLen) {
	float l = vlen(v);
	return l > maxLen && l > 1e-6f ? vmul(v, maxLen / l) : v;
}
int secondsToTicks(float s) { return static_cast<int>(s * static_cast<float>(kTicksPerSecond) + 0.5f); }

uint64_t fnv1a(uint64_t h, const void* data, size_t n) {
	const auto* p = static_cast<const unsigned char*>(data);
	for (size_t i = 0; i < n; ++i) {
		h ^= p[i];
		h *= 1099511628211ULL;
	}
	return h;
}
template <typename T> uint64_t fnvValue(uint64_t h, T v) { return fnv1a(h, &v, sizeof(T)); }

} // namespace

struct Simulation::Impl {
	struct Agent {
		b2BodyId body = b2_nullBodyId;
		Pcg32 rng;
		float mass = 1.0f;
		float wander = 0.0f;
		int target = -1;
		int decideIn = 0;
		int reactIn = 0;
		bool braking = false;
		uint32_t finishTick = 0;
	};

	MatchConfig cfg;
	b2WorldId world = b2_nullWorldId;
	std::vector<Agent> agents;
	std::vector<CompetitorState> states;
	std::vector<b2BodyId> obstacleBodies;
	std::vector<ObstacleState> obstacleStates;
	std::vector<Event> events;
	Pcg32 modeRng;

	uint32_t tick = 0;
	Phase phase = Phase::Countdown;
	int phaseTicksLeft = 0;
	uint32_t phaseStartTick = 0;
	uint32_t runStartTick = 0;
	int nextTopPlace = 1;
	int nextBottomPlace = 0;
	int winnerIdx = -1;
	uint32_t winnerTick = 0;
	int leaderIdx = -1;
	bool finished = false;
	float finishDir = -1.0f; // -1: finish line is above the start line

	explicit Impl(const MatchConfig& c) : cfg(c), modeRng(c.seed, 1u) { build(); }
	~Impl() {
		if (b2World_IsValid(world)) b2DestroyWorld(world);
	}

	int count() const { return static_cast<int>(states.size()); }
	bool isRaceLike() const { return cfg.mode.kind != ModeKind::LastStanding; }
	b2Vec2 center() const { return {cfg.arena.width * 0.5f, cfg.arena.height * 0.5f}; }

	// Last Standing: the platform shrinks after shrinkStartSeconds so every match ends with a duel.
	float platformRadius() const {
		const ModeParams& m = cfg.mode;
		if (m.kind != ModeKind::LastStanding || phase == Phase::Countdown) return m.platformRadius;
		uint32_t now = (phase == Phase::Celebration || phase == Phase::Done) ? phaseStartTick : tick;
		float t = static_cast<float>(now - runStartTick) * kDt;
		float end = std::max(m.shrinkStartSeconds + 1.0f, m.maxSeconds * 0.85f);
		float k = clampf((t - m.shrinkStartSeconds) / (end - m.shrinkStartSeconds), 0.0f, 1.0f);
		return m.platformRadius - (m.platformRadius - m.minPlatformRadius) * k;
	}

	void emit(EventType type, int a = -1, int b = -1, float value = 0.0f, int extra = 0) {
		Event e;
		e.tick = tick;
		e.type = type;
		e.a = a;
		e.b = b;
		e.value = value;
		e.extra = extra;
		events.push_back(e);
	}

	// ---------------------------------------------------------------- setup
	void build() {
		b2WorldDef wd = b2DefaultWorldDef();
		float g = cfg.arena.view == ViewKind::Side ? cfg.arena.gravity : 0.0f;
		wd.gravity = {0.0f, g};
		wd.hitEventThreshold = 1.0f;
		wd.enableSleep = false;
		wd.workerCount = 1;
		world = b2CreateWorld(&wd);

		finishDir = cfg.mode.finishY < cfg.mode.startY ? -1.0f : 1.0f;

		if (cfg.arena.walls) buildWalls();
		buildObstacles();
		buildCompetitors();

		nextBottomPlace = count();
		phase = Phase::Countdown;
		phaseTicksLeft = std::max(1, secondsToTicks(cfg.mode.countdownSeconds));
		emit(EventType::MatchStart);
		emit(EventType::PhaseChange, -1, -1, 0.0f, static_cast<int>(Phase::Countdown));
		readStates();
	}

	void buildWalls() {
		const float w = cfg.arena.width, h = cfg.arena.height, t = 0.5f;
		b2BodyDef bd = b2DefaultBodyDef();
		bd.userData = reinterpret_cast<void*>(kObstacleTag - 1); // generic wall
		b2BodyId body = b2CreateBody(world, &bd);
		b2ShapeDef sd = b2DefaultShapeDef();
		sd.material.friction = 0.2f;
		sd.material.restitution = 0.4f;
		sd.enableHitEvents = true;
		b2Polygon top = b2MakeOffsetBox(w * 0.5f + t, t * 0.5f, {w * 0.5f, -t * 0.5f}, b2Rot_identity);
		b2Polygon bottom = b2MakeOffsetBox(w * 0.5f + t, t * 0.5f, {w * 0.5f, h + t * 0.5f}, b2Rot_identity);
		b2Polygon left = b2MakeOffsetBox(t * 0.5f, h * 0.5f + t, {-t * 0.5f, h * 0.5f}, b2Rot_identity);
		b2Polygon right = b2MakeOffsetBox(t * 0.5f, h * 0.5f + t, {w + t * 0.5f, h * 0.5f}, b2Rot_identity);
		b2CreatePolygonShape(body, &sd, &top);
		b2CreatePolygonShape(body, &sd, &bottom);
		b2CreatePolygonShape(body, &sd, &left);
		b2CreatePolygonShape(body, &sd, &right);
	}

	void buildObstacles() {
		for (size_t j = 0; j < cfg.arena.obstacles.size(); ++j) {
			const ObstacleDef& o = cfg.arena.obstacles[j];
			b2BodyDef bd = b2DefaultBodyDef();
			bd.position = {o.x, o.y};
			bd.rotation = b2MakeRot(o.angle);
			bd.userData = reinterpret_cast<void*>(kObstacleTag + static_cast<intptr_t>(j));
			if (o.kind == ObstacleKind::Spinner) {
				bd.type = b2_kinematicBody;
				bd.angularVelocity = o.spin;
			}
			b2BodyId body = b2CreateBody(world, &bd);
			b2ShapeDef sd = b2DefaultShapeDef();
			sd.material.friction = 0.3f;
			sd.material.restitution = o.kind == ObstacleKind::Bumper ? std::max(o.bounce, 0.9f) : o.bounce;
			sd.enableHitEvents = true;
			if (o.kind == ObstacleKind::Bumper) {
				b2Circle c = {{0.0f, 0.0f}, o.radius};
				b2CreateCircleShape(body, &sd, &c);
			} else {
				b2Polygon p = b2MakeBox(o.w * 0.5f, o.h * 0.5f);
				b2CreatePolygonShape(body, &sd, &p);
			}
			obstacleBodies.push_back(body);
			ObstacleState s;
			s.x = o.x;
			s.y = o.y;
			s.angle = o.angle;
			obstacleStates.push_back(s);
		}
	}

	std::vector<b2Vec2> spawnPoints(int n) {
		std::vector<b2Vec2> pts(static_cast<size_t>(n));
		if (cfg.mode.kind == ModeKind::LastStanding) {
			const float r = cfg.mode.platformRadius * 0.6f;
			const float offset = modeRng.unit() * 6.2831853f;
			for (int i = 0; i < n; ++i) {
				float a = offset + 6.2831853f * static_cast<float>(i) / static_cast<float>(n);
				b2CosSin cs = b2ComputeCosSin(a);
				pts[static_cast<size_t>(i)] = vadd(center(), {cs.cosine * r, cs.sine * r});
			}
			return pts;
		}
		const float margin = 0.9f;
		const float span = cfg.arena.width - 2.0f * margin;
		std::vector<int> lanes(static_cast<size_t>(n));
		for (int i = 0; i < n; ++i) lanes[static_cast<size_t>(i)] = i;
		for (int i = n - 1; i > 0; --i) { // Fisher-Yates with the mode stream
			int j = modeRng.rangeInt(0, i);
			std::swap(lanes[static_cast<size_t>(i)], lanes[static_cast<size_t>(j)]);
		}
		for (int i = 0; i < n; ++i) {
			float lane = static_cast<float>(lanes[static_cast<size_t>(i)]);
			pts[static_cast<size_t>(i)] = {margin + span * (lane + 0.5f) / static_cast<float>(n), cfg.mode.startY};
		}
		return pts;
	}

	void buildCompetitors() {
		const int n = static_cast<int>(cfg.competitors.size());
		std::vector<b2Vec2> spawns = spawnPoints(n);
		agents.resize(static_cast<size_t>(n));
		states.resize(static_cast<size_t>(n));
		for (int i = 0; i < n; ++i) {
			const CompetitorDef& d = cfg.competitors[static_cast<size_t>(i)];
			Agent& a = agents[static_cast<size_t>(i)];
			a.rng = Pcg32(cfg.seed, 100u + static_cast<uint64_t>(i));
			a.decideIn = a.rng.rangeInt(0, 20);
			a.wander = a.rng.signedUnit() * 0.5f;

			b2BodyDef bd = b2DefaultBodyDef();
			bd.type = b2_dynamicBody;
			bd.position = spawns[static_cast<size_t>(i)];
			bd.linearDamping = cfg.arena.view == ViewKind::Side ? 0.05f : 1.2f;
			bd.angularDamping = 2.0f;
			bd.userData = reinterpret_cast<void*>(static_cast<intptr_t>(i + 1));
			a.body = b2CreateBody(world, &bd);

			b2ShapeDef sd = b2DefaultShapeDef();
			sd.density = std::max(0.05f, d.density);
			sd.material.friction = d.friction;
			sd.material.restitution = clampf(d.bounce, 0.0f, 1.0f);
			sd.enableHitEvents = true;
			const float s = std::max(0.1f, d.size);
			if (d.shape == ShapeKind::Box) {
				b2Polygon p = b2MakeRoundedBox(s * 0.9f, s * 0.9f, s * 0.1f);
				b2CreatePolygonShape(a.body, &sd, &p);
			} else if (d.shape == ShapeKind::Triangle) {
				b2Vec2 pts[3] = {{0.0f, -s}, {s * 0.8660254f, s * 0.5f}, {-s * 0.8660254f, s * 0.5f}};
				b2Hull hull = b2ComputeHull(pts, 3);
				b2Polygon p = b2MakePolygon(&hull, s * 0.08f);
				b2CreatePolygonShape(a.body, &sd, &p);
			} else {
				b2Circle c = {{0.0f, 0.0f}, s};
				b2CreateCircleShape(a.body, &sd, &c);
			}
			a.mass = b2Body_GetMass(a.body);
		}
	}

	// ---------------------------------------------------------------- phases
	void enterPhase(Phase p, int ticks) {
		phase = p;
		phaseTicksLeft = std::max(1, ticks);
		phaseStartTick = tick;
		emit(EventType::PhaseChange, -1, -1, static_cast<float>(ticks) * kDt, static_cast<int>(p));
		if (p == Phase::Red || p == Phase::Green) {
			for (int i = 0; i < count(); ++i) {
				Agent& a = agents[static_cast<size_t>(i)];
				const Personality& per = cfg.competitors[static_cast<size_t>(i)].personality;
				float reaction = per.reaction * (1.0f - 0.4f * per.caution);
				float seconds = 0.08f + reaction * 0.40f + a.rng.unit() * per.chaos * 0.25f;
				if (p == Phase::Red && a.rng.unit() < per.aggression * 0.25f) seconds += 0.25f; // greedy step
				a.reactIn = secondsToTicks(seconds);
			}
		}
	}

	void advancePhase() {
		if (phase == Phase::Celebration || phase == Phase::Done) {
			if (--phaseTicksLeft <= 0) {
				phase = Phase::Done;
				finished = true;
				emit(EventType::PhaseChange, -1, -1, 0.0f, static_cast<int>(Phase::Done));
				emit(EventType::MatchEnd, winnerIdx);
			}
			return;
		}
		if (--phaseTicksLeft > 0) return;
		switch (phase) {
		case Phase::Countdown:
			runStartTick = tick;
			if (cfg.mode.kind == ModeKind::RedLightGreenLight)
				enterPhase(Phase::Green, secondsToTicks(modeRng.range(cfg.mode.greenMin, cfg.mode.greenMax)));
			else
				enterPhase(Phase::Running, secondsToTicks(cfg.mode.maxSeconds));
			break;
		case Phase::Green:
			enterPhase(Phase::Red, secondsToTicks(modeRng.range(cfg.mode.redMin, cfg.mode.redMax)));
			break;
		case Phase::Red:
			enterPhase(Phase::Green, secondsToTicks(modeRng.range(cfg.mode.greenMin, cfg.mode.greenMax)));
			break;
		default:
			break;
		}
	}

	bool playing() const { return phase == Phase::Running || phase == Phase::Green || phase == Phase::Red; }

	// ---------------------------------------------------------------- AI
	void steer(int i, b2Vec2 desired, float strength) {
		Agent& a = agents[static_cast<size_t>(i)];
		const CompetitorDef& d = cfg.competitors[static_cast<size_t>(i)];
		b2Vec2 v = b2Body_GetLinearVelocity(a.body);
		b2Vec2 dv = vsub(desired, v);
		if (cfg.arena.view == ViewKind::Side) dv.y = 0.0f; // can only push sideways when gravity rules
		float k = 6.0f * d.accel * strength;
		b2Vec2 force = vclamp(vmul(dv, a.mass * k), a.mass * 14.0f * d.accel * strength);
		b2Body_ApplyForceToCenter(a.body, force, true);
	}

	int nearestActive(int i, float maxDist) const {
		int best = -1;
		float bestD = maxDist;
		const CompetitorState& me = states[static_cast<size_t>(i)];
		for (int j = 0; j < count(); ++j) {
			if (j == i || states[static_cast<size_t>(j)].status != Status::Active) continue;
			const CompetitorState& o = states[static_cast<size_t>(j)];
			float d = vlen({o.x - me.x, o.y - me.y});
			if (d < bestD) {
				bestD = d;
				best = j;
			}
		}
		return best;
	}

	void updateWander(Agent& a, const Personality& per) {
		a.wander = clampf(a.wander + a.rng.signedUnit() * 0.12f * (0.3f + per.chaos), -1.0f, 1.0f);
	}

	void aiRun(int i, float speedFactor) {
		Agent& a = agents[static_cast<size_t>(i)];
		const CompetitorDef& d = cfg.competitors[static_cast<size_t>(i)];
		const Personality& per = d.personality;
		const CompetitorState& me = states[static_cast<size_t>(i)];
		updateWander(a, per);
		if (--a.decideIn <= 0) {
			a.decideIn = 20 + a.rng.rangeInt(0, 20);
			a.target = a.rng.unit() < per.aggression * 0.35f ? nearestActive(i, 2.5f) : -1;
		}
		float speed = d.speed * speedFactor * (1.0f - 0.2f * per.caution);
		b2Vec2 desired = {a.wander * 0.45f * speed, finishDir * speed};
		if (a.target >= 0 && states[static_cast<size_t>(a.target)].status == Status::Active) {
			float dx = states[static_cast<size_t>(a.target)].x - me.x;
			desired.x += clampf(dx, -1.0f, 1.0f) * speed * 0.6f * per.aggression;
		}
		// keep away from side walls
		if (me.x < 0.8f) desired.x += speed * 0.5f;
		if (me.x > cfg.arena.width - 0.8f) desired.x -= speed * 0.5f;
		steer(i, vclamp(desired, speed), 1.0f);
	}

	void aiRedLight(int i) {
		Agent& a = agents[static_cast<size_t>(i)];
		if (phase == Phase::Green) {
			if (a.reactIn > 0) {
				--a.reactIn;
				if (a.braking) {
					steer(i, {0.0f, 0.0f}, 3.0f);
					return;
				}
			}
			a.braking = false;
			aiRun(i, 1.0f);
			return;
		}
		// Red: keeps running until it notices, then brakes hard
		if (a.reactIn > 0) {
			--a.reactIn;
			aiRun(i, 1.0f);
			return;
		}
		a.braking = true;
		steer(i, {0.0f, 0.0f}, 3.0f);
	}

	void aiLastStanding(int i) {
		Agent& a = agents[static_cast<size_t>(i)];
		const CompetitorDef& d = cfg.competitors[static_cast<size_t>(i)];
		const Personality& per = d.personality;
		const CompetitorState& me = states[static_cast<size_t>(i)];
		const b2Vec2 c = center();
		const float R = platformRadius();
		b2Vec2 p = {me.x, me.y};
		float dist = vlen(vsub(p, c));
		float edgeDanger = clampf((dist / R - 0.55f) / 0.4f, 0.0f, 1.0f);
		updateWander(a, per);

		if (--a.decideIn <= 0 || a.target < 0 || states[static_cast<size_t>(a.target)].status != Status::Active) {
			a.decideIn = 12 + static_cast<int>(per.reaction * 24.0f) + a.rng.rangeInt(0, 10);
			float bestScore = -1.0f;
			a.target = -1;
			for (int j = 0; j < count(); ++j) {
				if (j == i || states[static_cast<size_t>(j)].status != Status::Active) continue;
				const CompetitorState& o = states[static_cast<size_t>(j)];
				float dj = vlen({o.x - me.x, o.y - me.y});
				float theirEdge = vlen({o.x - c.x, o.y - c.y}) / R;
				float score = 1.0f / (dj + 0.5f) + theirEdge * per.aggression + a.rng.unit() * per.chaos * 0.5f;
				if (score > bestScore) {
					bestScore = score;
					a.target = j;
				}
			}
		}

		b2Vec2 dir = {0.0f, 0.0f};
		if (a.target >= 0) {
			const CompetitorState& t = states[static_cast<size_t>(a.target)];
			dir = vmul(vnorm({t.x - me.x, t.y - me.y}), 0.4f + per.aggression);
		}
		dir = vadd(dir, vmul(vnorm(vsub(c, p)), edgeDanger * (0.5f + per.caution) * 1.5f));
		b2Vec2 perp = vnorm({-(p.y - c.y), p.x - c.x});
		dir = vadd(dir, vmul(perp, a.wander * per.chaos * 0.6f));
		float speed = d.speed;
		if (a.target >= 0) {
			const CompetitorState& t = states[static_cast<size_t>(a.target)];
			float dt = vlen({t.x - me.x, t.y - me.y});
			if (dt < 1.6f) speed *= 1.0f + 0.6f * per.aggression; // charge
		}
		steer(i, vmul(vnorm(dir), speed), 1.4f);
	}

	void runAI() {
		if (!cfg.mode.aiEnabled || !playing()) return;
		for (int i = 0; i < count(); ++i) {
			if (states[static_cast<size_t>(i)].status != Status::Active) continue;
			switch (cfg.mode.kind) {
			case ModeKind::Race: aiRun(i, 1.0f); break;
			case ModeKind::RedLightGreenLight: aiRedLight(i); break;
			case ModeKind::LastStanding: aiLastStanding(i); break;
			}
		}
	}

	void idleBrake() {
		if (!cfg.mode.aiEnabled || cfg.arena.view == ViewKind::Side) return;
		if (phase != Phase::Countdown && phase != Phase::Celebration) return;
		for (int i = 0; i < count(); ++i)
			if (states[static_cast<size_t>(i)].status == Status::Active) steer(i, {0.0f, 0.0f}, 1.0f);
	}

	// ---------------------------------------------------------------- physics results
	int competitorFromBody(b2BodyId body) const {
		intptr_t tag = reinterpret_cast<intptr_t>(b2Body_GetUserData(body));
		if (tag > 0 && tag <= static_cast<intptr_t>(count())) return static_cast<int>(tag - 1);
		return -1;
	}
	int obstacleFromBody(b2BodyId body) const {
		intptr_t tag = reinterpret_cast<intptr_t>(b2Body_GetUserData(body));
		if (tag >= kObstacleTag) return static_cast<int>(tag - kObstacleTag);
		if (tag == kObstacleTag - 1) return -2; // arena wall
		return -1;
	}

	void processContacts() {
		b2ContactEvents ev = b2World_GetContactEvents(world);
		for (int k = 0; k < ev.hitCount; ++k) {
			const b2ContactHitEvent& h = ev.hitEvents[k];
			if (!b2Shape_IsValid(h.shapeIdA) || !b2Shape_IsValid(h.shapeIdB)) continue;
			b2BodyId ba = b2Shape_GetBody(h.shapeIdA);
			b2BodyId bb = b2Shape_GetBody(h.shapeIdB);
			int ca = competitorFromBody(ba), cb = competitorFromBody(bb);
			if (ca >= 0 && cb >= 0) {
				if (h.approachSpeed >= 1.5f) {
					emit(EventType::Collision, ca, cb, h.approachSpeed);
					states[static_cast<size_t>(ca)].lastHitTick = tick;
					states[static_cast<size_t>(cb)].lastHitTick = tick;
				}
				continue;
			}
			int comp = ca >= 0 ? ca : cb;
			int obs = ca >= 0 ? obstacleFromBody(bb) : obstacleFromBody(ba);
			if (comp < 0 || obs == -1) continue;
			if (obs >= 0) {
				emit(EventType::Bump, comp, obs, h.approachSpeed);
				states[static_cast<size_t>(comp)].lastHitTick = tick;
				if (cfg.arena.obstacles[static_cast<size_t>(obs)].kind == ObstacleKind::Bumper) {
					b2Vec2 n = ca >= 0 ? vmul(h.normal, -1.0f) : h.normal; // away from the bumper
					Agent& a = agents[static_cast<size_t>(comp)];
					if (b2Body_IsEnabled(a.body) && b2Body_GetType(a.body) == b2_dynamicBody)
						b2Body_ApplyLinearImpulseToCenter(a.body, vmul(n, a.mass * 2.0f), true);
				}
			}
		}
	}

	void readStates() {
		for (int i = 0; i < count(); ++i) {
			CompetitorState& s = states[static_cast<size_t>(i)];
			b2BodyId body = agents[static_cast<size_t>(i)].body;
			b2Vec2 p = b2Body_GetPosition(body);
			b2Vec2 v = b2Body_GetLinearVelocity(body);
			s.x = p.x;
			s.y = p.y;
			s.angle = b2Rot_GetAngle(b2Body_GetRotation(body));
			s.vx = v.x;
			s.vy = v.y;
		}
		for (size_t j = 0; j < obstacleBodies.size(); ++j) {
			b2Vec2 p = b2Body_GetPosition(obstacleBodies[j]);
			obstacleStates[j].x = p.x;
			obstacleStates[j].y = p.y;
			obstacleStates[j].angle = b2Rot_GetAngle(b2Body_GetRotation(obstacleBodies[j]));
		}
	}

	// ---------------------------------------------------------------- rules
	float progress(int i) const {
		const CompetitorState& s = states[static_cast<size_t>(i)];
		if (cfg.mode.kind == ModeKind::LastStanding) {
			b2Vec2 c = center();
			return -vlen({s.x - c.x, s.y - c.y});
		}
		if (s.status == Status::Finished) return 1000.0f - static_cast<float>(s.place);
		return (s.y - cfg.mode.startY) * finishDir;
	}

	void declareWinnerIfPlaced() {
		if (winnerIdx >= 0) return;
		for (int i = 0; i < count(); ++i) {
			if (states[static_cast<size_t>(i)].place == 1) {
				winnerIdx = i;
				winnerTick = tick;
				emit(EventType::Winner, i);
				return;
			}
		}
	}

	void finishCompetitor(int i) {
		CompetitorState& s = states[static_cast<size_t>(i)];
		s.status = Status::Finished;
		s.place = nextTopPlace++;
		agents[static_cast<size_t>(i)].finishTick = tick;
		b2Body_Disable(agents[static_cast<size_t>(i)].body);
		s.vx = s.vy = 0.0f;
		emit(EventType::Finished, i, -1, 0.0f, s.place);
		declareWinnerIfPlaced();
	}

	void eliminate(int i, bool frozen) {
		CompetitorState& s = states[static_cast<size_t>(i)];
		Agent& a = agents[static_cast<size_t>(i)];
		s.status = Status::Eliminated;
		s.place = nextBottomPlace--;
		if (frozen) {
			s.frozen = true;
			b2Body_SetLinearVelocity(a.body, {0.0f, 0.0f});
			b2Body_SetAngularVelocity(a.body, 0.0f);
			b2Body_SetType(a.body, b2_staticBody); // becomes an ice block others bump into
			emit(EventType::Frozen, i);
		} else {
			b2Body_Disable(a.body);
		}
		s.vx = s.vy = 0.0f;
		emit(EventType::Eliminated, i, -1, 0.0f, s.place);
		declareWinnerIfPlaced();
	}

	int activeCount() const {
		int n = 0;
		for (const auto& s : states) n += s.status == Status::Active ? 1 : 0;
		return n;
	}

	void applyRules() {
		const float W = cfg.arena.width, H = cfg.arena.height;
		for (int i = 0; i < count(); ++i) {
			CompetitorState& s = states[static_cast<size_t>(i)];
			if (s.status != Status::Active) continue;
			// escaped the arena: always out
			if (s.x < -1.0f || s.x > W + 1.0f || s.y < -1.0f || s.y > H + 1.0f) {
				eliminate(i, false);
				continue;
			}
			if (!playing()) continue;
			if (isRaceLike()) {
				bool crossed = finishDir < 0.0f ? s.y <= cfg.mode.finishY : s.y >= cfg.mode.finishY;
				if (crossed) {
					finishCompetitor(i);
					continue;
				}
			} else {
				b2Vec2 c = center();
				if (vlen({s.x - c.x, s.y - c.y}) > platformRadius() + 0.1f) {
					eliminate(i, false);
					continue;
				}
			}
			if (phase == Phase::Red && tick - phaseStartTick >= static_cast<uint32_t>(secondsToTicks(cfg.mode.redGrace))) {
				if (vlen({s.vx, s.vy}) > cfg.mode.moveTolerance) eliminate(i, true);
			}
		}
	}

	void rankRemainingAndCelebrate() {
		std::vector<int> rest;
		for (int i = 0; i < count(); ++i)
			if (states[static_cast<size_t>(i)].status == Status::Active) rest.push_back(i);
		std::stable_sort(rest.begin(), rest.end(), [&](int x, int y) { return progress(x) > progress(y); });
		for (int i : rest) {
			CompetitorState& s = states[static_cast<size_t>(i)];
			s.place = nextTopPlace++;
			if (cfg.mode.kind == ModeKind::LastStanding && s.place == 1) {
				// sole survivor keeps "Active" look; mark as finished for consumers
			}
			s.status = Status::Finished;
			emit(EventType::Finished, i, -1, 0.0f, s.place);
		}
		declareWinnerIfPlaced();
		enterPhase(Phase::Celebration, secondsToTicks(cfg.mode.celebrationSeconds));
	}

	void checkEnd() {
		if (phase == Phase::Countdown || phase == Phase::Celebration || phase == Phase::Done) return;
		const int active = activeCount();
		if (cfg.mode.kind == ModeKind::LastStanding) {
			if (active <= 1) rankRemainingAndCelebrate();
		} else {
			if (active == 0) rankRemainingAndCelebrate();
			else if (winnerIdx >= 0 && tick - winnerTick >= static_cast<uint32_t>(secondsToTicks(cfg.mode.settleSeconds)))
				rankRemainingAndCelebrate();
		}
		if (phase != Phase::Celebration &&
		    tick - runStartTick >= static_cast<uint32_t>(secondsToTicks(cfg.mode.maxSeconds)))
			rankRemainingAndCelebrate();
	}

	void updateLeader() {
		if (cfg.mode.kind == ModeKind::LastStanding || !playing() || tick % 15u != 0u) return;
		int best = -1;
		float bestP = -1e9f;
		for (int i = 0; i < count(); ++i) {
			if (states[static_cast<size_t>(i)].status == Status::Eliminated) continue;
			float p = progress(i);
			if (p > bestP + 0.05f) {
				bestP = p;
				best = i;
			}
		}
		if (best != leaderIdx) {
			if (leaderIdx >= 0 && best >= 0) emit(EventType::LeadChange, best, leaderIdx);
			leaderIdx = best;
		}
	}

	// ---------------------------------------------------------------- loop
	void step() {
		if (finished) return;
		++tick;
		advancePhase();
		if (finished) return;
		runAI();
		idleBrake();
		b2World_Step(world, kDt, kSubSteps);
		processContacts();
		readStates();
		applyRules();
		updateLeader();
		checkEnd();
	}

	uint64_t hash() const {
		uint64_t h = 1469598103934665603ULL;
		h = fnvValue(h, tick);
		h = fnvValue(h, static_cast<uint8_t>(phase));
		for (const auto& s : states) {
			h = fnvValue(h, s.x);
			h = fnvValue(h, s.y);
			h = fnvValue(h, s.angle);
			h = fnvValue(h, s.vx);
			h = fnvValue(h, s.vy);
			h = fnvValue(h, static_cast<uint8_t>(s.status));
			h = fnvValue(h, static_cast<int32_t>(s.place));
			h = fnvValue(h, static_cast<uint8_t>(s.frozen));
		}
		for (const auto& o : obstacleStates) {
			h = fnvValue(h, o.x);
			h = fnvValue(h, o.y);
			h = fnvValue(h, o.angle);
		}
		return h;
	}

	float excitement() const {
		int collisions = 0, leadChanges = 0, eliminations = 0;
		uint32_t firstFinish = 0, secondFinish = 0;
		std::vector<uint32_t> elimTicks;
		for (const Event& e : events) {
			switch (e.type) {
			case EventType::Collision:
				if (e.value > 2.0f) ++collisions;
				break;
			case EventType::Bump: ++collisions; break;
			case EventType::LeadChange: ++leadChanges; break;
			case EventType::Eliminated:
				++eliminations;
				elimTicks.push_back(e.tick);
				break;
			case EventType::Finished:
				if (e.extra == 1) firstFinish = e.tick;
				if (e.extra == 2) secondFinish = e.tick;
				break;
			default: break;
			}
		}
		float score = 0.0f;
		score += static_cast<float>(std::min(collisions, 30)) * 1.0f;
		score += static_cast<float>(std::min(leadChanges, 10)) * 3.0f;
		score += static_cast<float>(std::min(eliminations, 8)) * 2.0f;
		if (firstFinish > 0 && secondFinish > 0 && isRaceLike()) {
			float gap = static_cast<float>(secondFinish - firstFinish) * kDt;
			score += std::max(0.0f, 1.0f - gap / 3.0f) * 25.0f;
		}
		if (cfg.mode.kind == ModeKind::LastStanding && elimTicks.size() >= 2) {
			// a long final duel is exciting
			float duel = static_cast<float>(tick - elimTicks[elimTicks.size() - 2]) * kDt;
			score += clampf(duel / 8.0f, 0.0f, 1.0f) * 20.0f;
		}
		float seconds = static_cast<float>(tick) * kDt;
		if (seconds < 10.0f) score *= seconds / 10.0f;
		if (seconds > 70.0f) score *= 70.0f / seconds;
		return clampf(score, 0.0f, 100.0f);
	}
};

// -------------------------------------------------------------------- public API
Simulation::Simulation(const MatchConfig& config) : impl_(std::make_unique<Impl>(config)) {}
Simulation::~Simulation() = default;

void Simulation::step() { impl_->step(); }
uint32_t Simulation::run(uint32_t maxTicks) {
	uint32_t n = 0;
	while (!impl_->finished && n < maxTicks) {
		impl_->step();
		++n;
	}
	return n;
}
bool Simulation::done() const { return impl_->finished; }
uint32_t Simulation::tick() const { return impl_->tick; }
Phase Simulation::phase() const { return impl_->phase; }
float Simulation::platformRadius() const { return impl_->platformRadius(); }
float Simulation::phaseSecondsLeft() const { return static_cast<float>(std::max(0, impl_->phaseTicksLeft)) * kDt; }
const MatchConfig& Simulation::config() const { return impl_->cfg; }
const std::vector<CompetitorState>& Simulation::competitors() const { return impl_->states; }
const std::vector<ObstacleState>& Simulation::obstacles() const { return impl_->obstacleStates; }
const std::vector<Event>& Simulation::events() const { return impl_->events; }
int Simulation::winner() const { return impl_->winnerIdx; }
int Simulation::leader() const { return impl_->leaderIdx; }
uint64_t Simulation::stateHash() const { return impl_->hash(); }
float Simulation::excitement() const { return impl_->excitement(); }

std::vector<int> Simulation::ranking() const {
	std::vector<int> order;
	for (int i = 0; i < impl_->count(); ++i) order.push_back(i);
	const auto& st = impl_->states;
	std::stable_sort(order.begin(), order.end(), [&](int a, int b) {
		int pa = st[static_cast<size_t>(a)].place, pb = st[static_cast<size_t>(b)].place;
		if (pa == 0) pa = 1 << 20;
		if (pb == 0) pb = 1 << 20;
		return pa < pb;
	});
	return order;
}

std::vector<SeedScore> rankSeeds(const MatchConfig& base, uint64_t firstSeed, int count) {
	std::vector<SeedScore> out;
	const uint32_t maxTicks = static_cast<uint32_t>((base.mode.countdownSeconds + base.mode.maxSeconds +
	                                                 base.mode.settleSeconds + base.mode.celebrationSeconds + 5.0f) *
	                                                static_cast<float>(kTicksPerSecond));
	for (int k = 0; k < count; ++k) {
		MatchConfig cfg = base;
		cfg.seed = firstSeed + static_cast<uint64_t>(k);
		Simulation sim(cfg);
		sim.run(maxTicks);
		out.push_back({cfg.seed, sim.excitement(), sim.winner(), sim.tick()});
	}
	std::stable_sort(out.begin(), out.end(), [](const SeedScore& a, const SeedScore& b) {
		if (a.excitement != b.excitement) return a.excitement > b.excitement;
		return a.seed < b.seed;
	});
	return out;
}

} // namespace arena
