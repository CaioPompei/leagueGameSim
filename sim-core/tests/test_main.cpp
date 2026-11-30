// Minimal test runner (no external framework, so it builds anywhere the core builds).

#include "arena/presets.h"
#include "arena/simulation.h"

#include <cstdio>
#include <cstdlib>
#include <functional>
#include <string>
#include <vector>

using namespace arena;

namespace {

int g_failures = 0;

#define CHECK(cond)                                                                    \
	do {                                                                               \
		if (!(cond)) {                                                                 \
			std::printf("    FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond);            \
			++g_failures;                                                              \
		}                                                                              \
	} while (0)

constexpr uint32_t kMaxTicks = 60u * 200u;

const ModeKind kModes[] = {ModeKind::Race, ModeKind::LastStanding, ModeKind::RedLightGreenLight};
const char* modeName(ModeKind k) {
	switch (k) {
	case ModeKind::Race: return "race";
	case ModeKind::LastStanding: return "last_standing";
	case ModeKind::RedLightGreenLight: return "red_light";
	}
	return "?";
}

void testSameSeedSameMatch() {
	for (ModeKind m : kModes) {
		MatchConfig cfg = makePreset(m, 6, 42);
		Simulation a(cfg), b(cfg);
		a.run(kMaxTicks);
		b.run(kMaxTicks);
		CHECK(a.done());
		CHECK(a.tick() == b.tick());
		CHECK(a.stateHash() == b.stateHash());
		CHECK(a.events().size() == b.events().size());
		CHECK(a.winner() == b.winner());
	}
}

void testDifferentSeedsDiffer() {
	for (ModeKind m : kModes) {
		int distinct = 0;
		uint64_t first = 0;
		for (uint64_t s = 1; s <= 5; ++s) {
			Simulation sim(makePreset(m, 6, s));
			sim.run(kMaxTicks);
			if (s == 1) first = sim.stateHash();
			else if (sim.stateHash() != first) ++distinct;
		}
		CHECK(distinct >= 3);
	}
}

void testMatchesFinishWithFullRanking() {
	for (ModeKind m : kModes) {
		for (uint64_t s = 1; s <= 10; ++s) {
			Simulation sim(makePreset(m, 6, s));
			sim.run(kMaxTicks);
			CHECK(sim.done());
			CHECK(sim.winner() >= 0);
			std::vector<int> r = sim.ranking();
			CHECK(r.size() == 6);
			std::vector<bool> seen(7, false);
			for (const auto& c : sim.competitors()) {
				CHECK(c.place >= 1 && c.place <= 6);
				if (c.place >= 1 && c.place <= 6) {
					CHECK(!seen[static_cast<size_t>(c.place)]);
					seen[static_cast<size_t>(c.place)] = true;
				}
			}
			CHECK(sim.competitors()[static_cast<size_t>(sim.winner())].place == 1);
		}
	}
}

void testStepByStepEqualsRun() {
	MatchConfig cfg = makePreset(ModeKind::RedLightGreenLight, 5, 7);
	Simulation a(cfg), b(cfg);
	a.run(kMaxTicks);
	while (!b.done()) b.step();
	CHECK(a.stateHash() == b.stateHash());
}

void testRedLightFreezesSomeone() {
	int matchesWithFreeze = 0;
	for (uint64_t s = 1; s <= 10; ++s) {
		Simulation sim(makePreset(ModeKind::RedLightGreenLight, 6, s));
		sim.run(kMaxTicks);
		for (const Event& e : sim.events())
			if (e.type == EventType::Frozen) {
				++matchesWithFreeze;
				break;
			}
	}
	CHECK(matchesWithFreeze >= 3);
}

void testRankSeeds() {
	MatchConfig cfg = makePreset(ModeKind::Race, 6, 1);
	auto ranked = rankSeeds(cfg, 100, 8);
	CHECK(ranked.size() == 8);
	for (size_t i = 1; i < ranked.size(); ++i) CHECK(ranked[i - 1].excitement >= ranked[i].excitement);
	auto again = rankSeeds(cfg, 100, 8);
	CHECK(again[0].seed == ranked[0].seed);
}

void printGoldenHashes() {
	// Printed so CI on different CPUs can compare: the values must match across platforms.
	for (ModeKind m : kModes) {
		Simulation sim(makePreset(m, 6, 12345));
		sim.run(kMaxTicks);
		std::printf("    golden %-14s ticks=%u winner=%d hash=%016llx excitement=%.1f\n", modeName(m), sim.tick(),
		            sim.winner(), static_cast<unsigned long long>(sim.stateHash()), sim.excitement());
	}
}

} // namespace

int main() {
	const std::vector<std::pair<const char*, std::function<void()>>> tests = {
		{"same seed -> same match", testSameSeedSameMatch},
		{"different seeds differ", testDifferentSeedsDiffer},
		{"matches finish with full ranking", testMatchesFinishWithFullRanking},
		{"step() == run()", testStepByStepEqualsRun},
		{"red light freezes someone", testRedLightFreezesSomeone},
		{"rankSeeds sorted and stable", testRankSeeds},
		{"golden hashes", printGoldenHashes},
	};
	for (const auto& t : tests) {
		int before = g_failures;
		t.second();
		std::printf("%s %s\n", g_failures == before ? "[ ok ]" : "[FAIL]", t.first);
	}
	std::printf("%d failure(s)\n", g_failures);
	return g_failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
