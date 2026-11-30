#pragma once

#include "arena/types.h"

#include <memory>
#include <vector>

namespace arena {

// Deterministic match simulation. Same MatchConfig + same kEngineVersion = same match,
// bit for bit, on every platform. Knows nothing about rendering.
class Simulation {
public:
	explicit Simulation(const MatchConfig& config);
	~Simulation();
	Simulation(const Simulation&) = delete;
	Simulation& operator=(const Simulation&) = delete;

	// Advances one fixed tick (1/60 s). No-op once done().
	void step();
	// Runs until done() or maxTicks, returns ticks advanced.
	uint32_t run(uint32_t maxTicks);

	bool done() const;
	uint32_t tick() const;
	Phase phase() const;
	float phaseSecondsLeft() const;
	float platformRadius() const; // Last Standing: current (shrinking) platform radius

	const MatchConfig& config() const;
	const std::vector<CompetitorState>& competitors() const;
	const std::vector<ObstacleState>& obstacles() const;
	// Every event since the start, in order. Consumers keep their own read cursor.
	const std::vector<Event>& events() const;

	int winner() const;              // -1 until decided
	std::vector<int> ranking() const; // competitor indices by final place (valid when done)
	int leader() const;              // current leader by progress, -1 if none

	uint64_t stateHash() const;      // FNV-1a over the full dynamic state
	float excitement() const;        // heuristic 0..100 computed from the event log

private:
	struct Impl;
	std::unique_ptr<Impl> impl_;
};

// Simulates several seeds headless and returns them sorted by excitement (best first).
struct SeedScore {
	uint64_t seed;
	float excitement;
	int winner;
	uint32_t ticks;
};
std::vector<SeedScore> rankSeeds(const MatchConfig& base, uint64_t firstSeed, int count);

} // namespace arena
