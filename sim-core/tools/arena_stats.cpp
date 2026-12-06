// Behaviour metrics over many seeds, to tune the AI and the collisions with numbers instead of
// impressions. Headless, uses only the public API.
//
//   arena_stats <race|last_standing|red_light|match.json> [seeds=30] [content_folder=app/content]
//   arena_stats trace <race|last_standing|red_light|match.json> <seed> <out.csv> [content_folder]
//
// Metrics per match, averaged:
//   seconds        match length
//   hits           competitor-on-competitor hits >= 2 m/s (real impacts, not leaning)
//   hard           hits >= 3.5 m/s
//   maxHit         fastest impact (m/s)
//   bumps          hits on obstacles
//   pushing        share of competitor-time spent touching a rival at < 0.6 m/s relative speed
//   lateral        sum |sideways speed| / sum |speed|: 0 = dead straight lines
//   outs           eliminations
//   leads          lead changes
//   dash/shove/block/feint  how often each move is used
//   push..spare     how often each social event happens (engine v5)

#include "arena/content_files.h"
#include "arena/presets.h"
#include "arena/simulation.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

using namespace arena;

namespace {

bool makeConfig(const char* what, uint64_t seed, const char* folder, MatchConfig& cfg) {
	if (std::strcmp(what, "race") == 0) cfg = makePreset(ModeKind::Race, 6, seed);
	else if (std::strcmp(what, "last_standing") == 0) cfg = makePreset(ModeKind::LastStanding, 6, seed);
	else if (std::strcmp(what, "red_light") == 0) cfg = makePreset(ModeKind::RedLightGreenLight, 6, seed);
	else {
		static content::Library* lib = nullptr;
		if (!lib) {
			lib = new content::Library();
			content::loadFolder(*lib, folder);
		}
		std::string text;
		json::Value doc;
		if (!content::readTextFile(what, text) || !json::parse(text, doc)) {
			std::fprintf(stderr, "cannot read %s\n", what);
			return false;
		}
		doc.set("seed", json::Value(static_cast<int64_t>(seed)));
		content::ResolvedMatch r = lib->resolve(doc);
		for (const auto& e : r.errors) std::fprintf(stderr, "%s\n", e.c_str());
		if (!r.ok()) return false;
		cfg = r.config;
	}
	cfg.seed = seed;
	return true;
}

struct Stats {
	double seconds = 0, hits = 0, hard = 0, maxHit = 0, bumps = 0, pushing = 0, lateral = 0, outs = 0, leads = 0, dash = 0, shove = 0, block = 0, feint = 0;
	double social[10] = {}; // Push .. Spare (engine v5)
};

Stats measure(const MatchConfig& cfg, FILE* trace) {
	Stats s;
	Simulation sim(cfg);
	const int n = static_cast<int>(cfg.competitors.size());
	double contact = 0, samples = 0, side = 0, total = 0;
	const bool race = cfg.mode.kind != ModeKind::LastStanding;
	if (trace) std::fprintf(trace, "tick,i,x,y,vx,vy,status\n");
	while (!sim.done() && sim.tick() < 60u * 300u) {
		sim.step();
		const auto& cs = sim.competitors();
		for (int i = 0; i < n; ++i) {
			const auto& a = cs[static_cast<size_t>(i)];
			if (trace && sim.tick() % 3 == 0)
				std::fprintf(trace, "%u,%d,%.3f,%.3f,%.3f,%.3f,%d\n", sim.tick(), i, a.x, a.y, a.vx, a.vy,
				             static_cast<int>(a.status));
			if (a.status != Status::Active) continue;
			samples += 1;
			const float speed = std::sqrt(a.vx * a.vx + a.vy * a.vy);
			total += speed;
			if (race) side += std::fabs(a.vx);
			else {
				// sideways = across the line to the platform centre
				float cx = cfg.arena.platform.x, cy = cfg.arena.platform.y;
				float dx = a.x - cx, dy = a.y - cy, d = std::sqrt(dx * dx + dy * dy);
				if (d > 1e-3f) side += std::fabs((-dy * a.vx + dx * a.vy) / d);
			}
			for (int j = 0; j < n; ++j) {
				if (j == i) continue;
				const auto& b = cs[static_cast<size_t>(j)];
				if (b.status == Status::Eliminated && !b.frozen) continue;
				float dx = b.x - a.x, dy = b.y - a.y;
				float touch = cfg.competitors[static_cast<size_t>(i)].size + cfg.competitors[static_cast<size_t>(j)].size + 0.06f;
				float rv = std::sqrt((b.vx - a.vx) * (b.vx - a.vx) + (b.vy - a.vy) * (b.vy - a.vy));
				if (dx * dx + dy * dy < touch * touch && rv < 0.6f) {
					contact += 1;
					break;
				}
			}
		}
	}
	for (const Event& e : sim.events()) {
		if (e.type == EventType::Collision && e.value >= 2.0f) {
			s.hits += 1;
			if (e.value >= 3.5f) s.hard += 1;
			if (e.value > s.maxHit) s.maxHit = e.value;
		}
		if (e.type == EventType::Bump) s.bumps += 1;
		if (e.type == EventType::Eliminated) s.outs += 1;
		if (e.type == EventType::LeadChange) s.leads += 1;
		if (e.type == EventType::Dash) s.dash += 1;
		if (e.type == EventType::Shove) s.shove += 1;
		if (e.type == EventType::Block) s.block += 1;
		if (e.type == EventType::Feint) s.feint += 1;
		if (e.type >= EventType::Push && e.type <= EventType::Spare) s.social[static_cast<int>(e.type) - static_cast<int>(EventType::Push)] += 1;
	}
	s.seconds = sim.tick() / 60.0;
	s.pushing = samples > 0 ? contact / samples : 0;
	s.lateral = total > 0 ? side / total : 0;
	return s;
}

} // namespace

int main(int argc, char** argv) {
	if (argc < 2) {
		std::fprintf(stderr, "usage: %s <mode|match.json> [seeds] [content_folder]\n       %s trace <mode|match.json> <seed> <out.csv> [content_folder]\n", argv[0], argv[0]);
		return 2;
	}
	if (std::strcmp(argv[1], "story") == 0) {
		// arena_stats story <mode|match.json> <seed> [content_folder]: who did what to whom, and
		// each competitor's goal every second, to read how the social brain plays out.
		if (argc < 4) return 2;
		MatchConfig cfg;
		if (!makeConfig(argv[2], std::strtoull(argv[3], nullptr, 10), argc > 4 ? argv[4] : "app/content", cfg)) return 1;
		static const char* evn[] = {"start", "phase", "hit", "bump", "OUT", "frozen", "finish", "WIN", "lead", "end", "dash",
		                            "shove", "block", "feint", "push", "grudge", "protect", "separate", "taunt", "panic",
		                            "mourn", "betray", "befriend", "spare"};
		static const char* gn[] = {"obj", "hunt", "revenge", "guard", "lurk", "separate", "flee", "pose", "mourn"};
		auto nm = [&](int i) { return i >= 0 && static_cast<size_t>(i) < cfg.competitors.size() ? (cfg.competitors[static_cast<size_t>(i)].name + "/" + cfg.competitors[static_cast<size_t>(i)].character.archetype) : std::string("-"); };
		Simulation sim(cfg);
		size_t cursor = 0;
		while (!sim.done() && sim.tick() < 60u * 120u) {
			sim.step();
			const auto& ev = sim.events();
			for (; cursor < ev.size(); ++cursor) {
				const Event& e = ev[cursor];
				if (e.type == EventType::Collision || e.type == EventType::Bump || e.type == EventType::PhaseChange || e.type == EventType::LeadChange) continue;
				std::printf("%6.2f %-9s %s -> %s%s\n", e.tick / 60.0, evn[static_cast<int>(e.type)], nm(e.a).c_str(), nm(e.b).c_str(),
				            e.type == EventType::Protect || e.type == EventType::Separate ? (" (vs " + nm(e.extra) + ")").c_str() : "");
			}
			if (sim.tick() % 60u == 0u) {
				std::printf("%6.2f   goals:", sim.tick() / 60.0);
				const auto& cs = sim.competitors();
				for (size_t i = 0; i < cs.size(); ++i)
					if (cs[i].status == Status::Active)
						std::printf(" %s=%s%s", cfg.competitors[i].name.c_str(), gn[static_cast<int>(cs[i].goal)],
						            cs[i].goalTarget >= 0 ? ("(" + cfg.competitors[static_cast<size_t>(cs[i].goalTarget)].name + ")").c_str() : "");
				std::printf("\n");
			}
		}
		return 0;
	}
	if (std::strcmp(argv[1], "trace") == 0) {
		if (argc < 5) return 2;
		MatchConfig cfg;
		if (!makeConfig(argv[2], std::strtoull(argv[3], nullptr, 10), argc > 5 ? argv[5] : "app/content", cfg)) return 1;
		FILE* f = std::fopen(argv[4], "w");
		if (!f) return 1;
		Stats s = measure(cfg, f);
		std::fclose(f);
		std::printf("seconds=%.1f hits=%.0f hard=%.0f pushing=%.2f lateral=%.2f\n", s.seconds, s.hits, s.hard, s.pushing, s.lateral);
		return 0;
	}
	const int seeds = argc > 2 ? std::atoi(argv[2]) : 30;
	const char* folder = argc > 3 ? argv[3] : "app/content";
	Stats sum;
	for (int k = 1; k <= seeds; ++k) {
		MatchConfig cfg;
		if (!makeConfig(argv[1], static_cast<uint64_t>(k), folder, cfg)) return 1;
		Stats s = measure(cfg, nullptr);
		sum.seconds += s.seconds;
		sum.hits += s.hits;
		sum.hard += s.hard;
		sum.maxHit += s.maxHit;
		sum.bumps += s.bumps;
		sum.pushing += s.pushing;
		sum.lateral += s.lateral;
		sum.outs += s.outs;
		sum.leads += s.leads;
		sum.dash += s.dash;
		sum.shove += s.shove;
		sum.block += s.block;
		sum.feint += s.feint;
		for (int q = 0; q < 10; ++q) sum.social[q] += s.social[q];
	}
	const double k = seeds;
	std::printf("%-16s seconds=%5.1f hits=%5.1f hard=%5.1f maxHit=%4.1f bumps=%5.1f pushing=%4.2f lateral=%4.2f outs=%4.1f leads=%4.1f | dash=%4.1f shove=%4.1f block=%4.1f feint=%4.1f\n",
	            argv[1], sum.seconds / k, sum.hits / k, sum.hard / k, sum.maxHit / k, sum.bumps / k, sum.pushing / k,
	            sum.lateral / k, sum.outs / k, sum.leads / k, sum.dash / k, sum.shove / k, sum.block / k, sum.feint / k);
	std::printf("%-16s push=%4.1f grudge=%4.1f protect=%4.1f separate=%4.1f taunt=%4.1f panic=%4.1f mourn=%4.1f betray=%4.1f friend=%4.1f spare=%4.1f\n", "",
	            sum.social[0] / k, sum.social[1] / k, sum.social[2] / k, sum.social[3] / k, sum.social[4] / k,
	            sum.social[5] / k, sum.social[6] / k, sum.social[7] / k, sum.social[8] / k, sum.social[9] / k);
	return 0;
}
