// Headless runner: simulates matches without any rendering.
//
//   arena_cli <race|last_standing|red_light> [competitors=6] [seed=1] [seeds_to_rank=1]
//
// With seeds_to_rank > 1 it prints the most exciting seeds first ("find the best match").

#include "arena/presets.h"
#include "arena/simulation.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>

using namespace arena;

int main(int argc, char** argv) {
	if (argc < 2) {
		std::fprintf(stderr, "usage: %s <race|last_standing|red_light> [competitors] [seed] [seeds_to_rank]\n", argv[0]);
		return 2;
	}
	ModeKind mode = ModeKind::Race;
	if (std::strcmp(argv[1], "last_standing") == 0) mode = ModeKind::LastStanding;
	else if (std::strcmp(argv[1], "red_light") == 0) mode = ModeKind::RedLightGreenLight;

	int n = argc > 2 ? std::atoi(argv[2]) : 6;
	uint64_t seed = argc > 3 ? std::strtoull(argv[3], nullptr, 10) : 1;
	int rank = argc > 4 ? std::atoi(argv[4]) : 1;
	MatchConfig cfg = makePreset(mode, n, seed);

	if (rank > 1) {
		for (const SeedScore& s : rankSeeds(cfg, seed, rank))
			std::printf("seed=%llu excitement=%.1f winner=%s seconds=%.1f\n", static_cast<unsigned long long>(s.seed),
			            s.excitement, s.winner >= 0 ? cfg.competitors[static_cast<size_t>(s.winner)].name.c_str() : "-",
			            static_cast<float>(s.ticks) / kTicksPerSecond);
		return 0;
	}

	Simulation sim(cfg);
	sim.run(60u * 300u);
	std::printf("engine=%u seed=%llu ticks=%u hash=%016llx excitement=%.1f\n", kEngineVersion,
	            static_cast<unsigned long long>(seed), sim.tick(), static_cast<unsigned long long>(sim.stateHash()),
	            sim.excitement());
	for (int i : sim.ranking()) {
		const auto& c = sim.competitors()[static_cast<size_t>(i)];
		std::printf("  %d. %-10s %s\n", c.place, cfg.competitors[static_cast<size_t>(i)].name.c_str(),
		            c.frozen ? "(frozen)" : "");
	}
	int collisions = 0, freezes = 0, leads = 0;
	for (const Event& e : sim.events()) {
		collisions += e.type == EventType::Collision;
		freezes += e.type == EventType::Frozen;
		leads += e.type == EventType::LeadChange;
	}
	std::printf("events=%zu collisions=%d frozen=%d lead_changes=%d\n", sim.events().size(), collisions, freezes, leads);
	return 0;
}
