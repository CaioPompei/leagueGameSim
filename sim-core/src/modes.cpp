#include "modes.h"

#include <algorithm>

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

	void think(World& w, int i) const override { run(w, i, 1.0f); }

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
	// Head for the finish line, wander a little and sometimes shoulder a nearby rival.
	static void run(World& w, int i, float speedFactor) {
		Brain& a = w.brain(i);
		const Stats& d = w.stat(i);
		const Personality& per = a.personality;
		const Body& me = w.body(i);
		updateWander(a);
		if (--a.decideIn <= 0) {
			a.decideIn = 20 + a.rng.rangeInt(0, 20);
			a.target = a.rng.unit() < per.aggression * 0.35f ? nearestActive(w, i, 2.5f) : -1;
		}
		float speed = d.speed * speedFactor * (1.0f - 0.2f * per.caution);
		b2Vec2 desired = {a.wander * 0.45f * speed, w.finishDir * speed};
		if (a.target >= 0 && w.active(a.target)) {
			float dx = w.body(a.target).x - me.x;
			desired.x += clampf(dx, -1.0f, 1.0f) * speed * 0.6f * per.aggression;
		}
		// keep away from side walls
		if (me.x < 0.8f) desired.x += speed * 0.5f;
		if (me.x > w.cfg.arena.width - 0.8f) desired.x -= speed * 0.5f;
		w.want(i, vclamp(desired, speed), 1.0f);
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
		if (w.phase == Phase::Green) {
			if (a.reactIn > 0) {
				--a.reactIn;
				if (a.braking) {
					w.want(i, {0.0f, 0.0f}, 3.0f);
					return;
				}
			}
			a.braking = false;
			run(w, i, 1.0f);
			return;
		}
		// Red: keeps running until it notices, then brakes hard
		if (a.reactIn > 0) {
			--a.reactIn;
			run(w, i, 1.0f);
			return;
		}
		a.braking = true;
		w.want(i, {0.0f, 0.0f}, 3.0f);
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

	void think(World& w, int i) const override {
		Brain& a = w.brain(i);
		const Stats& d = w.stat(i);
		const Personality& per = a.personality;
		const Body& me = w.body(i);
		const b2Vec2 c = w.platformCenter();
		const float R = platformRadius(w);
		b2Vec2 p = {me.x, me.y};
		float dist = vlen(vsub(p, c));
		float edgeDanger = clampf((dist / R - 0.55f) / 0.4f, 0.0f, 1.0f);
		updateWander(a);

		if (--a.decideIn <= 0 || a.target < 0 || !w.active(a.target)) {
			a.decideIn = 12 + static_cast<int>(per.reaction * 24.0f) + a.rng.rangeInt(0, 10);
			float bestScore = -1.0f;
			a.target = -1;
			for (int j = 0; j < w.count(); ++j) {
				if (j == i || !w.active(j) || w.team(j) == w.team(i)) continue;
				const Body& o = w.body(j);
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
			const Body& t = w.body(a.target);
			dir = vmul(vnorm({t.x - me.x, t.y - me.y}), 0.4f + per.aggression);
		}
		dir = vadd(dir, vmul(vnorm(vsub(c, p)), edgeDanger * (0.5f + per.caution) * 1.5f));
		b2Vec2 perp = vnorm({-(p.y - c.y), p.x - c.x});
		dir = vadd(dir, vmul(perp, a.wander * per.chaos * 0.6f));
		float speed = d.speed;
		if (a.target >= 0) {
			const Body& t = w.body(a.target);
			float dt = vlen({t.x - me.x, t.y - me.y});
			if (dt < 1.6f) speed *= 1.0f + 0.6f * per.aggression; // charge
		}
		w.want(i, vmul(vnorm(dir), speed), 1.4f);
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
