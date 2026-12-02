#include "modes.h"

#include "brain.h"

#include <algorithm>
#include <cmath>

namespace arena::detail {

void ModeRules::startRunning(World& w) const { enterPhase(w, Phase::Running, secondsToTicks(w.cfg.mode.maxSeconds)); }

float ModeRules::platformRadius(const World& w) const { return w.cfg.arena.platform.radius; }

namespace {

// ================================================================== Race
// Needs: finish line, spawn line. First across the line wins.
class RaceRules : public ModeRules {
public:
	std::vector<b2Vec2> spawnPoints(World& w, int n) const override {
		std::vector<b2Vec2> pts(static_cast<size_t>(n));
		const Marker& line = w.markers.get(w.spawnLine);
		const float margin = line.margin;
		const float span = w.cfg.arena.width - 2.0f * margin;
		std::vector<int> lanes(static_cast<size_t>(n));
		for (int i = 0; i < n; ++i) lanes[static_cast<size_t>(i)] = i;
		for (int i = n - 1; i > 0; --i) { // Fisher-Yates with the mode stream
			int j = w.modeRng.rangeInt(0, i);
			std::swap(lanes[static_cast<size_t>(i)], lanes[static_cast<size_t>(j)]);
		}
		for (int i = 0; i < n; ++i) {
			float lane = static_cast<float>(lanes[static_cast<size_t>(i)]);
			pts[static_cast<size_t>(i)] = {margin + span * (lane + 0.5f) / static_cast<float>(n), line.y};
		}
		return pts;
	}

	void think(World& w, int i) const override {
		if (runManoeuvre(w, i)) return;
		if (senseRivals(w, i, senseOptions(w, i, true))) {
			runManoeuvre(w, i);
			return;
		}
		run(w, i, 1.0f, true);
	}

	void judge(World& w, int i) const override { crossedFinish(w, i); }

	void checkEnd(World& w) const override {
		const int active = w.activeCount();
		if (active == 0) rankRemainingAndCelebrate(w);
		else if (w.winnerIdx >= 0 &&
		         w.tick - w.winnerTick >= static_cast<uint32_t>(secondsToTicks(w.cfg.mode.settleSeconds)))
			rankRemainingAndCelebrate(w);
	}

	float progress(const World& w, int i) const override {
		const Contestant& c = w.contestant(i);
		if (c.status == Status::Finished) return 1000.0f - static_cast<float>(c.place);
		return (w.body(i).y - w.spawnY()) * w.finishDir;
	}

	float excitementBonus(const World&, uint32_t firstFinish, uint32_t secondFinish,
	                      const std::vector<uint32_t>&) const override {
		if (firstFinish > 0 && secondFinish > 0) {
			float gap = static_cast<float>(secondFinish - firstFinish) * kDt;
			return std::max(0.0f, 1.0f - gap / 3.0f) * 25.0f;
		}
		return 0.0f;
	}

protected:
	// Sidestep towards the middle of the track.
	static SenseOptions senseOptions(const World& w, int i, bool allowCharge) {
		SenseOptions o;
		o.safeDir = {w.cfg.arena.width * 0.5f - w.body(i).x, 0.0f};
		o.allowCharge = allowCharge;
		return o;
	}

	// Head for the finish line around obstacles and slower rivals, wander a little, and now and
	// then ram a rival who is close.
	static void run(World& w, int i, float speedFactor, bool allowCharge) {
		Brain& a = w.brain(i);
		const Stats& d = w.stat(i);
		const Personality& per = a.personality;
		const Body& me = w.body(i);
		updateWander(a);
		if (--a.decideIn <= 0) {
			a.decideIn = 20 + a.rng.rangeInt(0, 20);
			a.target = -1;
			if (a.rng.unit() < per.aggression * 0.5f) {
				int rival = nearestActive(w, i, 2.2f);
				if (rival >= 0 && allowCharge && canCharge(w, i)) {
					startCharge(w, i, rival);
					runManoeuvre(w, i);
					return;
				}
			}
		}
		float speed = d.speed * speedFactor * (1.0f - 0.2f * per.caution);
		const b2Vec2 fwd = {0.0f, w.finishDir};
		// Reads the track ahead and picks a lane early; avoidance only handles the surprises.
		if (--a.laneIn <= 0 || a.laneX < 0.0f) {
			a.laneIn = 10 + static_cast<int>(per.reaction * 14.0f) + a.rng.rangeInt(0, 6);
			a.laneX = pickLane(w, i);
		}
		const float toLane = clampf((a.laneX - me.x) * 1.6f, -speed, speed);
		b2Vec2 desired = {toLane + a.wander * 0.25f * speed, w.finishDir * speed};
		desired = vadd(desired, vmul(avoidance(w, i, fwd, speed, true), 0.7f));
		// keep away from side walls
		if (me.x < 0.8f) desired.x += speed * 0.5f;
		if (me.x > w.cfg.arena.width - 0.8f) desired.x -= speed * 0.5f;
		w.want(i, vclamp(desired, speed), 1.0f);
	}

	// Scores lanes across the track by what blocks them over the next few metres (closer blocks
	// count more), plus how far it would have to swerve and how crowded the lane is. The careful
	// look further ahead and keep wider gaps.
	static float pickLane(World& w, int i) {
		Brain& a = w.brain(i);
		const Personality& per = a.personality;
		const Body& me = w.body(i);
		const float r = w.sizeOf(i);
		const float width = w.cfg.arena.width;
		const float look = 3.0f + 2.5f * per.caution;
		const float margin = 0.1f + 0.35f * per.caution;
		constexpr int kLanes = 9;
		float best = 1e9f, bestX = me.x;
		for (int k = 0; k < kLanes; ++k) {
			const float x = 0.7f + (width - 1.4f) * static_cast<float>(k) / static_cast<float>(kLanes - 1);
			float cost = std::abs(x - me.x) * (0.25f + 0.25f * per.caution);
			// The path there is a straight line, so an obstacle counts where the path passes it.
			auto blocked = [&](float ox, float oy, float halfX, float weight) {
				const float ahead = (oy - me.y) * w.finishDir;
				if (ahead < -0.3f || ahead > look) return;
				const float along = clampf(ahead / 2.0f, 0.0f, 1.0f); // reaches the lane after ~2 m
				const float px = me.x + (x - me.x) * along;
				const float gap = std::abs(ox - px) - halfX - r - margin;
				if (gap >= 0.0f) return;
				cost += weight * (1.5f - ahead / look) * (0.4f - gap);
			};
			for (size_t o = 0; o < w.obstacleEntities.size(); ++o) {
				const Entity e = w.obstacleEntities[o];
				const Body& ob = w.bodies.get(e);
				const Shape& sh = w.shapes.get(e);
				const ObstacleKind kind = w.obstacles.get(e).kind;
				if (kind == ObstacleKind::Bumper) blocked(ob.x, ob.y, sh.radius, 2.0f);
				else if (kind == ObstacleKind::Spinner) blocked(ob.x, ob.y, sh.halfW, 3.0f);
				else {
					b2CosSin cs = b2ComputeCosSin(ob.angle);
					const float hx = std::abs(cs.cosine) * sh.halfW + std::abs(cs.sine) * sh.halfH;
					blocked(ob.x, ob.y, hx, 3.0f);
				}
			}
			for (int j = 0; j < w.count(); ++j) {
				if (j == i || !w.active(j)) continue;
				const Body& o = w.body(j);
				if ((o.vy - me.vy) * w.finishDir > 0.3f) continue; // pulling away: not in the way
				blocked(o.x, o.y, w.sizeOf(j), 0.8f);
			}
			for (int j = 0; j < w.count(); ++j) // ice blocks
				if (w.contestant(j).frozen) blocked(w.body(j).x, w.body(j).y, w.sizeOf(j), 2.0f);
			cost += a.rng.unit() * 0.25f * per.chaos;
			if (cost < best) {
				best = cost;
				bestX = x;
			}
		}
		return bestX;
	}

	static bool crossedFinish(World& w, int i) {
		const float y = w.body(i).y;
		const float finishY = w.finishY();
		bool crossed = w.finishDir < 0.0f ? y <= finishY : y >= finishY;
		if (crossed) finishCompetitor(w, i);
		return crossed;
	}
};

// ================================================================== Red Light, Green Light
// Needs: finish line, spawn line. A race where moving during red freezes you.
class RedLightRules : public RaceRules {
public:
	void startRunning(World& w) const override {
		enterPhase(w, Phase::Green, secondsToTicks(w.modeRng.range(w.cfg.mode.greenMin, w.cfg.mode.greenMax)));
	}

	void phaseExpired(World& w) const override {
		const ModeParams& m = w.cfg.mode;
		if (w.phase == Phase::Green) enterPhase(w, Phase::Red, secondsToTicks(w.modeRng.range(m.redMin, m.redMax)));
		else if (w.phase == Phase::Red)
			enterPhase(w, Phase::Green, secondsToTicks(w.modeRng.range(m.greenMin, m.greenMax)));
	}

	// Every competitor notices the light change after its own reaction time.
	void onEnterPhase(World& w, Phase p) const override {
		if (p != Phase::Red && p != Phase::Green) return;
		for (int i = 0; i < w.count(); ++i) {
			Brain& a = w.brain(i);
			const Personality& per = a.personality;
			float reaction = per.reaction * (1.0f - 0.4f * per.caution);
			float seconds = 0.08f + reaction * 0.40f + a.rng.unit() * per.chaos * 0.25f;
			if (p == Phase::Red && a.rng.unit() < per.aggression * 0.25f) seconds += 0.25f; // greedy step
			a.reactIn = secondsToTicks(seconds);
		}
	}

	void think(World& w, int i) const override {
		Brain& a = w.brain(i);
		const ModeParams& m = w.cfg.mode;
		if (w.phase == Phase::Green) {
			if (a.reactIn > 0) {
				--a.reactIn;
				if (a.braking) {
					w.want(i, {0.0f, 0.0f}, 3.0f);
					return;
				}
			}
			a.braking = false;
			if (runManoeuvre(w, i)) return;
			// Ramming is only safe early in the green: late, the light may turn mid-dash.
			const float green = static_cast<float>(w.tick - w.phaseStartTick) * kDt;
			const bool early = green < m.greenMin * 0.6f;
			if (senseRivals(w, i, senseOptions(w, i, early))) {
				runManoeuvre(w, i);
				return;
			}
			// The longer the green lasts, the closer the red: careful ones ease off.
			float risk = clampf((green - m.greenMin) / (m.greenMax - m.greenMin + 0.01f), 0.0f, 1.0f);
			run(w, i, 1.0f - a.personality.caution * 0.45f * risk, early);
			return;
		}
		// Red: keeps going until it notices, then brakes hard. A dash in progress keeps flying.
		if (a.stun > 0 || a.action == Action::Dash || a.action == Action::Recover) {
			runManoeuvre(w, i);
			return;
		}
		a.action = Action::Cruise;
		if (a.reactIn > 0) {
			--a.reactIn;
			run(w, i, 1.0f, false);
			return;
		}
		// Careful ones stomp on the brakes; reckless ones skid on (and risk the ice).
		a.braking = true;
		w.want(i, {0.0f, 0.0f}, 1.8f + 2.2f * a.personality.caution);
	}

	void judge(World& w, int i) const override {
		if (crossedFinish(w, i)) return;
		if (w.phase == Phase::Red &&
		    w.tick - w.phaseStartTick >= static_cast<uint32_t>(secondsToTicks(w.cfg.mode.redGrace))) {
			const Body& b = w.body(i);
			if (vlen({b.vx, b.vy}) > w.cfg.mode.moveTolerance) eliminate(w, i, true);
		}
	}
};

// ================================================================== Last Standing
// Needs: platform. The platform shrinks; falling off eliminates; the last one on it wins.
class LastStandingRules : public ModeRules {
public:
	std::vector<b2Vec2> spawnPoints(World& w, int n) const override {
		std::vector<b2Vec2> pts(static_cast<size_t>(n));
		const b2Vec2 c = w.platformCenter();
		const float r = w.cfg.arena.platform.radius * 0.6f;
		const float offset = w.modeRng.unit() * 6.2831853f;
		for (int i = 0; i < n; ++i) {
			float a = offset + 6.2831853f * static_cast<float>(i) / static_cast<float>(n);
			b2CosSin cs = b2ComputeCosSin(a);
			pts[static_cast<size_t>(i)] = vadd(c, {cs.cosine * r, cs.sine * r});
		}
		return pts;
	}

	// The platform shrinks after shrinkStartSeconds so every match ends with a duel.
	float platformRadius(const World& w) const override {
		const ModeParams& m = w.cfg.mode;
		const float start = w.cfg.arena.platform.radius;
		if (w.phase == Phase::Countdown) return start;
		uint32_t now = (w.phase == Phase::Celebration || w.phase == Phase::Done) ? w.phaseStartTick : w.tick;
		float t = static_cast<float>(now - w.runStartTick) * kDt;
		float end = std::max(m.shrinkStartSeconds + 1.0f, m.maxSeconds * 0.85f);
		float k = clampf((t - m.shrinkStartSeconds) / (end - m.shrinkStartSeconds), 0.0f, 1.0f);
		return start - (start - m.minPlatformRadius) * k;
	}

	// Picks a victim, works its way between the victim and the centre (so a hit sends them
	// outwards), then rams. Keeps off the edge, sidesteps incoming rams and dodges the spinner.
	void think(World& w, int i) const override {
		if (runManoeuvre(w, i)) return;
		Brain& a = w.brain(i);
		const Stats& d = w.stat(i);
		const Personality& per = a.personality;
		const Body& me = w.body(i);
		const b2Vec2 c = w.platformCenter();
		const float R = platformRadius(w);
		const b2Vec2 p = {me.x, me.y};
		const b2Vec2 toCenter = vsub(c, p);
		const float dist = vlen(toCenter);
		const float edge = dist / R; // 0 centre .. 1 edge
		updateWander(a);

		SenseOptions opt;
		opt.safeDir = toCenter;
		opt.allowCharge = edge < 0.8f;
		if (senseRivals(w, i, opt)) {
			runManoeuvre(w, i);
			return;
		}

		if (--a.decideIn <= 0 || a.target < 0 || !w.active(a.target)) {
			a.decideIn = 12 + static_cast<int>(per.reaction * 24.0f) + a.rng.rangeInt(0, 10);
			float bestScore = -1.0f;
			a.target = -1;
			for (int j = 0; j < w.count(); ++j) {
				if (j == i || !w.active(j) || w.team(j) == w.team(i)) continue;
				const Body& o = w.body(j);
				float dj = vlen({o.x - me.x, o.y - me.y});
				float theirEdge = vlen({o.x - c.x, o.y - c.y}) / R;
				float nearHazard = 0.0f;
				hazardPush(w, {o.x, o.y}, w.sizeOf(j), nearHazard);
				float score = 1.0f / (dj + 0.5f) + (theirEdge + 0.6f * nearHazard) * per.aggression +
				              a.rng.unit() * per.chaos * 0.5f;
				if (score > bestScore) {
					bestScore = score;
					a.target = j;
				}
			}
		}

		const float speed = d.speed;
		b2Vec2 desired = {0.0f, 0.0f};
		float strength = 1.4f;
		if (a.target >= 0) {
			const Body& t = w.body(a.target);
			const b2Vec2 tp = {t.x, t.y};
			// Where a hit should send them: off the nearest edge, or into the spinner or a bumper
			// when they stand next to one.
			float nearHazard = 0.0f;
			const b2Vec2 intoHazard = hazardPush(w, tp, w.sizeOf(a.target), nearHazard);
			const float theirEdge = vlen(vsub(tp, c)) / R;
			b2Vec2 out = vnorm(vsub(tp, c));
			if (nearHazard > 0.0f)
				out = vnorm(vadd(vmul(out, 0.3f + theirEdge * theirEdge), vmul(intoHazard, 1.2f * nearHazard)));
			if (vlen(out) < 0.5f) out = vnorm(vsub(tp, c));
			const b2Vec2 toT = vsub(tp, p);
			const float dt = vlen(toT);
			const float lined = dot(vnorm(toT), out);       // 1 = I'm right behind them, centre side
			const bool canRam = canCharge(w, i) && dt < 2.6f && edge < 0.75f;
			if (canRam && lined > 0.45f && a.rng.unit() < 0.06f + 0.12f * per.aggression) {
				startCharge(w, i, a.target);
				runManoeuvre(w, i);
				return;
			}
			// Get into position: between them and the centre, at ramming distance.
			const b2Vec2 spot = vsub(tp, vmul(out, 1.3f));
			const b2Vec2 toSpot = vsub(spot, p);
			const float arrive = clampf(vlen(toSpot) / 0.8f, 0.3f, 1.0f);
			desired = vmul(vnorm(toSpot), speed * arrive);
			// Circle around them rather than through them.
			if (dt < 1.4f && lined < 0.3f) {
				b2Vec2 around = sideOf(vnorm(toT), toCenter, a.side);
				desired = vadd(desired, vmul(around, speed * 0.6f));
			}
		}
		// Edge danger: careful ones come back sooner and harder.
		const float danger = clampf((edge - 0.5f + 0.15f * per.caution) / 0.35f, 0.0f, 1.0f);
		desired = vadd(desired, vmul(vnorm(toCenter), danger * (0.6f + per.caution) * speed * 1.4f));
		if (danger > 0.6f) strength = 2.0f;
		// Keep clear of the spinner's sweep and the bumpers myself.
		desired = vadd(desired, vmul(hazardRepel(w, i), speed * (0.8f + 0.8f * per.caution)));
		// A little restlessness.
		b2Vec2 perp = vnorm({-(p.y - c.y), p.x - c.x});
		desired = vadd(desired, vmul(perp, a.wander * per.chaos * 0.6f));
		b2Vec2 heading = vnorm(desired);
		if (vlen(heading) > 0.5f) desired = vadd(desired, avoidance(w, i, heading, speed, false));
		w.want(i, vclamp(desired, speed * 1.1f), strength);
	}

	void judge(World& w, int i) const override {
		const Body& b = w.body(i);
		const b2Vec2 c = w.platformCenter();
		if (vlen({b.x - c.x, b.y - c.y}) > platformRadius(w) + 0.1f) eliminate(w, i, false);
	}

	void checkEnd(World& w) const override {
		if (w.activeCount() <= 1) rankRemainingAndCelebrate(w);
	}

	float progress(const World& w, int i) const override {
		const Body& b = w.body(i);
		const b2Vec2 c = w.platformCenter();
		return -vlen({b.x - c.x, b.y - c.y});
	}

	bool tracksLeader() const override { return false; }

	float excitementBonus(const World& w, uint32_t, uint32_t, const std::vector<uint32_t>& elimTicks) const override {
		if (elimTicks.size() < 2) return 0.0f;
		// a long final duel is exciting
		float duel = static_cast<float>(w.tick - elimTicks[elimTicks.size() - 2]) * kDt;
		return clampf(duel / 8.0f, 0.0f, 1.0f) * 20.0f;
	}

private:
	// Direction from a body at p (radius r) into the nearest spinner/bumper, with closeness 0..1
	// (1 = touching it, 0 = 1.2 m or more away).
	static b2Vec2 hazardPush(const World& w, b2Vec2 p, float r, float& closeness) {
		closeness = 0.0f;
		b2Vec2 dir = {0.0f, 0.0f};
		for (size_t o = 0; o < w.obstacleEntities.size(); ++o) {
			const Entity e = w.obstacleEntities[o];
			const ObstacleKind kind = w.obstacles.get(e).kind;
			if (kind != ObstacleKind::Spinner && kind != ObstacleKind::Bumper) continue;
			const Body& ob = w.bodies.get(e);
			const Shape& sh = w.shapes.get(e);
			const float reach = kind == ObstacleKind::Spinner ? sh.halfW : sh.radius;
			const b2Vec2 to = vsub({ob.x, ob.y}, p);
			const float gap = vlen(to) - reach - r;
			const float k = clampf(1.0f - gap / 1.2f, 0.0f, 1.0f);
			if (k > closeness) {
				closeness = k;
				dir = vnorm(to);
			}
		}
		return dir;
	}

	// Away from any spinner sweep or bumper I'm about to touch, 0..1 in strength.
	static b2Vec2 hazardRepel(World& w, int i) {
		const Brain& a = w.brain(i);
		const b2Vec2 me = {w.body(i).x, w.body(i).y};
		const float r = w.sizeOf(i);
		const float keep = 0.35f + 0.4f * a.personality.caution;
		b2Vec2 push = {0.0f, 0.0f};
		for (size_t o = 0; o < w.obstacleEntities.size(); ++o) {
			const Entity e = w.obstacleEntities[o];
			const ObstacleKind kind = w.obstacles.get(e).kind;
			if (kind != ObstacleKind::Spinner && kind != ObstacleKind::Bumper) continue;
			const Body& ob = w.bodies.get(e);
			const Shape& sh = w.shapes.get(e);
			const float reach = kind == ObstacleKind::Spinner ? sh.halfW : sh.radius;
			const b2Vec2 away = vsub(me, {ob.x, ob.y});
			const float gap = vlen(away) - reach - r;
			if (gap >= keep) continue;
			push = vadd(push, vmul(vnorm(away), clampf(1.0f - gap / keep, 0.0f, 1.0f)));
		}
		return vclamp(push, 1.0f);
	}

	static b2Vec2 sideOf(b2Vec2 dir, b2Vec2 prefer, float fallback) {
		b2Vec2 perp = {-dir.y, dir.x};
		float d = dot(perp, prefer);
		if (d < -1e-4f || (d <= 1e-4f && fallback < 0.0f)) perp = vmul(perp, -1.0f);
		return perp;
	}
};

const RaceRules kRace;
const RedLightRules kRedLight;
const LastStandingRules kLastStanding;

} // namespace

const ModeRules& rulesFor(ModeKind kind) {
	switch (kind) {
	case ModeKind::LastStanding: return kLastStanding;
	case ModeKind::RedLightGreenLight: return kRedLight;
	case ModeKind::Race: break;
	}
	return kRace;
}

} // namespace arena::detail
