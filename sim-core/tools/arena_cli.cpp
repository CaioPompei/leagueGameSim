// Headless runner: simulates matches without any rendering.
//
//   arena_cli <race|last_standing|red_light> [competitors=6] [seed=1] [seeds_to_rank=1]
//   arena_cli match <match.json> [content_folder=app/content] [seeds_to_rank=1]
//   arena_cli check [content_folder=app/content]
//
// With seeds_to_rank > 1 it prints the most exciting seeds first ("find the best match").
// "match" plays a Match document from the content library; "check" validates a content folder.

#include "arena/content_files.h"
#include "arena/presets.h"
#include "arena/simulation.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>

using namespace arena;

namespace {

bool loadContent(content::Library& lib, const char* folder) {
	int n = 0;
	auto errors = content::loadFolder(lib, folder, &n);
	for (const auto& e : lib.check()) errors.push_back(e);
	for (const auto& e : errors) std::fprintf(stderr, "%s\n", e.c_str());
	std::printf("content: %d documents from %s, %zu problem(s)\n", n, folder, errors.size());
	return errors.empty();
}

} // namespace

int main(int argc, char** argv) {
	if (argc < 2) {
		std::fprintf(stderr,
		             "usage: %s <race|last_standing|red_light> [competitors] [seed] [seeds_to_rank]\n"
		             "       %s match <match.json> [content_folder] [seeds_to_rank]\n"
		             "       %s check [content_folder]\n",
		             argv[0], argv[0], argv[0]);
		return 2;
	}
	MatchConfig cfg;
	int rank = 1;
	uint64_t seed = 1;
	if (std::strcmp(argv[1], "check") == 0) {
		content::Library lib;
		return loadContent(lib, argc > 2 ? argv[2] : "app/content") ? 0 : 1;
	} else if (std::strcmp(argv[1], "match") == 0) {
		if (argc < 3) {
			std::fprintf(stderr, "match: missing the match file\n");
			return 2;
		}
		content::Library lib;
		loadContent(lib, argc > 3 ? argv[3] : "app/content");
		std::string text;
		json::Value doc;
		json::ParseError pe;
		if (!content::readTextFile(argv[2], text) || !json::parse(text, doc, &pe)) {
			std::fprintf(stderr, "%s: %s\n", argv[2], text.empty() ? "cannot read" : pe.str().c_str());
			return 1;
		}
		content::ResolvedMatch r = lib.resolve(doc);
		for (const auto& e : r.errors) std::fprintf(stderr, "%s: %s\n", argv[2], e.c_str());
		if (!r.ok()) return 1;
		cfg = r.config;
		seed = cfg.seed;
		rank = argc > 4 ? std::atoi(argv[4]) : 1;
	} else {
		ModeKind mode = ModeKind::Race;
		if (std::strcmp(argv[1], "last_standing") == 0) mode = ModeKind::LastStanding;
		else if (std::strcmp(argv[1], "red_light") == 0) mode = ModeKind::RedLightGreenLight;
		int n = argc > 2 ? std::atoi(argv[2]) : 6;
		seed = argc > 3 ? std::strtoull(argv[3], nullptr, 10) : 1;
		rank = argc > 4 ? std::atoi(argv[4]) : 1;
		cfg = makePreset(mode, n, seed);
	}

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
