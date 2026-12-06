#include "arena/simulation.h"

#include "modes.h"
#include "world.h"

#include <algorithm>
#include <cstdint>

// The match loop and the public API. The world (entities and components) is built in
// systems.cpp, the per-mode behaviour lives in modes.cpp.

namespace arena {
namespace {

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
	detail::World w;
	// Read-only snapshots for consumers, refreshed after every tick.
	std::vector<CompetitorState> states;
	std::vector<ObstacleState> obstacleStates;

	explicit Impl(const MatchConfig& c) {
		w.cfg = c;
		w.modeRng = Pcg32(c.seed, 1u);
		detail::buildWorld(w);
		publish();
	}
	~Impl() {
		if (b2World_IsValid(w.physics)) b2DestroyWorld(w.physics);
	}

	void step() {
		using namespace detail;
		if (w.finished) return;
		++w.tick;
		phaseSystem(w);
		if (w.finished) return;
		brainSystem(w);
		idleBrakeSystem(w);
		steeringSystem(w);
		physicsSystem(w);
		syncSystem(w);
		rulesSystem(w);
		leaderSystem(w);
		endSystem(w);
		publish();
	}

	void publish() {
		states.resize(static_cast<size_t>(w.count()));
		for (int i = 0; i < w.count(); ++i) {
			const detail::Body& b = w.body(i);
			const detail::Contestant& c = w.contestant(i);
			CompetitorState& s = states[static_cast<size_t>(i)];
			s.x = b.x;
			s.y = b.y;
			s.angle = b.angle;
			s.vx = b.vx;
			s.vy = b.vy;
			s.status = c.status;
			s.frozen = c.frozen;
			s.place = c.place;
			s.lastHitTick = c.lastHitTick;
			const detail::Brain& br = w.brain(i);
			s.face = br.face;
			s.goal = br.goal;
			s.goalTarget = br.goalTarget;
		}
		obstacleStates.resize(w.obstacleEntities.size());
		for (size_t j = 0; j < w.obstacleEntities.size(); ++j) {
			const detail::Body& b = w.bodies.get(w.obstacleEntities[j]);
			obstacleStates[j] = ObstacleState{b.x, b.y, b.angle};
		}
	}

	uint64_t hash() const {
		uint64_t h = 1469598103934665603ULL;
		h = fnvValue(h, w.tick);
		h = fnvValue(h, static_cast<uint8_t>(w.phase));
		for (int i = 0; i < w.count(); ++i) {
			const detail::Body& b = w.body(i);
			const detail::Contestant& c = w.contestant(i);
			h = fnvValue(h, b.x);
			h = fnvValue(h, b.y);
			h = fnvValue(h, b.angle);
			h = fnvValue(h, b.vx);
			h = fnvValue(h, b.vy);
			h = fnvValue(h, static_cast<uint8_t>(c.status));
			h = fnvValue(h, static_cast<int32_t>(c.place));
			h = fnvValue(h, static_cast<uint8_t>(c.frozen));
		}
		for (detail::Entity e : w.obstacleEntities) {
			const detail::Body& b = w.bodies.get(e);
			h = fnvValue(h, b.x);
			h = fnvValue(h, b.y);
			h = fnvValue(h, b.angle);
		}
		return h;
	}

	float excitement() const {
		int collisions = 0, leadChanges = 0, eliminations = 0;
		uint32_t firstFinish = 0, secondFinish = 0;
		std::vector<uint32_t> elimTicks;
		for (const Event& e : w.events) {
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
		score += w.rules->excitementBonus(w, firstFinish, secondFinish, elimTicks);
		float seconds = static_cast<float>(w.tick) * kDt;
		if (seconds < 10.0f) score *= seconds / 10.0f;
		if (seconds > 70.0f) score *= 70.0f / seconds;
		return detail::clampf(score, 0.0f, 100.0f);
	}
};

// -------------------------------------------------------------------- public API
Simulation::Simulation(const MatchConfig& config) : impl_(std::make_unique<Impl>(config)) {}
Simulation::~Simulation() = default;

void Simulation::step() { impl_->step(); }
uint32_t Simulation::run(uint32_t maxTicks) {
	uint32_t n = 0;
	while (!impl_->w.finished && n < maxTicks) {
		impl_->step();
		++n;
	}
	return n;
}
bool Simulation::done() const { return impl_->w.finished; }
uint32_t Simulation::tick() const { return impl_->w.tick; }
Phase Simulation::phase() const { return impl_->w.phase; }
float Simulation::platformRadius() const { return impl_->w.rules->platformRadius(impl_->w); }
float Simulation::phaseSecondsLeft() const { return static_cast<float>(std::max(0, impl_->w.phaseTicksLeft)) * kDt; }
const MatchConfig& Simulation::config() const { return impl_->w.cfg; }
const std::vector<CompetitorState>& Simulation::competitors() const { return impl_->states; }
const std::vector<ObstacleState>& Simulation::obstacles() const { return impl_->obstacleStates; }
const std::vector<Event>& Simulation::events() const { return impl_->w.events; }
int Simulation::winner() const { return impl_->w.winnerIdx; }
int Simulation::leader() const { return impl_->w.leaderIdx; }
uint64_t Simulation::stateHash() const { return impl_->hash(); }
float Simulation::excitement() const { return impl_->excitement(); }

std::vector<int> Simulation::ranking() const {
	std::vector<int> order;
	for (int i = 0; i < impl_->w.count(); ++i) order.push_back(i);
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
