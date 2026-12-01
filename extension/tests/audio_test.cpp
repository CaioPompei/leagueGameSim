// Tests of the offline audio path: planner, mixer, loudness and limiter, and full matches mixed with
// the real clip bank. See CMakeLists.txt in this folder for how to build and run it.

#include "audio_mixer.h"
#include "audio_plan.h"

#include "arena/presets.h"
#include "arena/simulation.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

using namespace arena_audio;

static int failures = 0;

#define CHECK(cond, ...)                                                                                  \
	do {                                                                                                  \
		if (!(cond)) {                                                                                    \
			++failures;                                                                                   \
			std::printf("FAIL %s:%d: %s  ", __FILE__, __LINE__, #cond);                                  \
			std::printf(__VA_ARGS__);                                                                     \
			std::printf("\n");                                                                            \
		}                                                                                                 \
	} while (0)

static std::vector<uint8_t> read_file(const std::string& path) {
	std::ifstream f(path, std::ios::binary);
	return std::vector<uint8_t>((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

// Every file listed in bank.json, without a JSON library: the generator writes one path per line.
static bool load_bank(Bank& bank) {
	const std::string dir = ARENA_AUDIO_DIR;
	std::ifstream f(dir + "/bank.json");
	if (!f) return false;
	std::string line, group;
	bool in_groups = false;
	while (std::getline(f, line)) {
		if (line.find("\"groups\"") != std::string::npos) { in_groups = true; continue; }
		if (!in_groups) continue;
		const size_t q1 = line.find('"');
		if (q1 == std::string::npos) continue;
		const size_t q2 = line.find('"', q1 + 1);
		const std::string tok = line.substr(q1 + 1, q2 - q1 - 1);
		if (line.find(':') != std::string::npos && line.find('[') != std::string::npos) {
			group = tok;
		} else if (tok.size() > 4 && tok.substr(tok.size() - 4) == ".wav") {
			std::vector<uint8_t> bytes = read_file(dir + "/" + tok);
			std::string err;
			if (!bank.add_wav(group, bytes.data(), bytes.size(), err)) {
				std::printf("cannot load %s: %s\n", tok.c_str(), err.c_str());
				return false;
			}
		}
	}
	return bank.group_count() > 0;
}

static void test_sync() {
	// An impulse cue on tick t must start on sample t * 800 exactly, at any rate.
	Bank bank;
	Clip click;
	click.channels = 1;
	click.data = { 0.5f, 0.25f, 0.0f, 0.0f };
	bank.add_clip("click", click);
	Plan plan;
	for (uint32_t t : { 1u, 37u, 600u }) {
		Cue c;
		c.tick = t;
		c.group = "click";
		c.rate = t == 37 ? 1.07f : 1.0f;
		plan.cues.push_back(c);
	}
	MixSettings st;
	st.normalize = false;
	st.highpass_hz = 5.0f;
	MixStats stats;
	const int64_t frames = 700 * kSamplesPerTick;
	std::vector<int16_t> pcm = render(bank, plan, frames, st, &stats);
	CHECK(static_cast<int64_t>(pcm.size()) == frames * 2, "size %zu", pcm.size());
	CHECK(stats.cues_played == 3, "played %d", stats.cues_played);
	for (uint32_t t : { 1u, 37u, 600u }) {
		const int64_t at = static_cast<int64_t>(t) * kSamplesPerTick;
		CHECK(pcm[static_cast<size_t>(at - 1) * 2] == 0 || t == 1, "silence before tick %u", t);
		CHECK(pcm[static_cast<size_t>(at) * 2] > 8000, "onset on sample %lld for tick %u: %d", static_cast<long long>(at), t,
				pcm[static_cast<size_t>(at) * 2]);
	}
	CHECK(pcm[static_cast<size_t>(kSamplesPerTick - 1) * 2] == 0, "sample before the first onset is silent");
}

static void test_loudness() {
	// A 997 Hz sine at -20 dBFS on both channels measures -20 LUFS (+/- 0.2).
	const int64_t frames = kSampleRate * 5;
	std::vector<float> x(static_cast<size_t>(frames) * 2);
	const float a = std::pow(10.0f, -20.0f / 20.0f);
	for (int64_t i = 0; i < frames; ++i) {
		const float v = a * static_cast<float>(std::sin(2.0 * 3.14159265358979 * 997.0 * static_cast<double>(i) / kSampleRate));
		x[static_cast<size_t>(i) * 2] = v;
		x[static_cast<size_t>(i) * 2 + 1] = v;
	}
	const double l = integrated_lufs(x.data(), frames);
	CHECK(std::fabs(l + 20.0) < 0.2, "lufs %.2f", l);
}

static void test_limiter() {
	// A clip far above full scale comes out under the -1 dBFS ceiling with no hard clipping steps.
	Bank bank;
	Clip loud;
	loud.channels = 1;
	for (int i = 0; i < kSampleRate / 2; ++i) loud.data.push_back(i % 200 < 100 ? 3.0f : -3.0f);
	bank.add_clip("loud", loud);
	Plan plan;
	Cue c;
	c.tick = 30;
	c.group = "loud";
	plan.cues.push_back(c);
	MixSettings st;
	st.normalize = false;
	MixStats stats;
	std::vector<int16_t> pcm = render(bank, plan, kSampleRate * 2, st, &stats);
	CHECK(stats.peak_db <= -0.99, "peak %.2f dBFS", stats.peak_db);
	CHECK(stats.limited_ms > 400.0, "limited %.0f ms", stats.limited_ms);
}

static void test_countdown_and_music() {
	MatchInfo info;
	info.mode = arena::ModeKind::Race;
	info.competitors = 4;
	Planner p(info);
	arena::Event e;
	e.type = arena::EventType::PhaseChange;
	e.extra = static_cast<int>(arena::Phase::Countdown);
	e.value = 2.0f;
	e.tick = 0;
	p.feed(e);
	e.tick = 120;
	e.extra = static_cast<int>(arena::Phase::Running);
	e.value = 60.0f;
	p.feed(e);
	const Plan& plan = p.plan();
	std::vector<uint32_t> blips, go;
	for (const Cue& c : plan.cues) {
		if (c.group == "countdown") blips.push_back(c.tick);
		if (c.group == "go") go.push_back(c.tick);
	}
	CHECK(blips.size() == 2 && blips[0] == 0 && blips[1] == 60, "blips %zu", blips.size());
	CHECK(go.size() == 1 && go[0] == 120, "go");
	CHECK(plan.music_origin == 120 * kSamplesPerTick, "music origin %lld", static_cast<long long>(plan.music_origin));
	// Tension enters exactly 8 bars after GO.
	p.advance(120 + 2000);
	bool tension = false;
	for (const MusicCue& m : p.plan().music) {
		if (m.layer == LAYER_TENSION) tension = m.sample == plan.music_origin + 8 * kBarSamples;
	}
	CHECK(tension, "tension at 8 bars");
}

struct ModeCase {
	arena::ModeKind kind;
	const char* name;
};

static void test_matches(const Bank& bank, const char* out_dir) {
	for (ModeCase mc : { ModeCase{ arena::ModeKind::Race, "race" }, ModeCase{ arena::ModeKind::LastStanding, "last_standing" },
				 ModeCase{ arena::ModeKind::RedLightGreenLight, "red_light" } }) {
		arena::MatchConfig cfg = arena::makePreset(mc.kind, 6, 7);
		arena::Simulation sim(cfg);
		sim.run(60 * 300);
		const uint32_t frames = sim.tick() + 1 + 150; // + the exporter's 2.5 s tail
		MatchInfo info;
		info.mode = mc.kind;
		info.competitors = static_cast<int>(cfg.competitors.size());
		for (const auto& o : cfg.arena.obstacles) info.obstacles.push_back(o.kind);

		// Live (incremental, as the preview does it) and offline plans must be identical.
		Plan offline = plan_match(info, sim.events(), frames);
		Planner live(info);
		size_t k = 0;
		const auto& ev = sim.events();
		for (uint32_t t = 0; t <= frames; ++t) {
			while (k < ev.size() && ev[k].tick == t) live.feed(ev[k++]);
			live.advance(t);
		}
		bool same = live.plan().cues.size() == offline.cues.size() && live.plan().music.size() == offline.music.size();
		for (size_t i = 0; same && i < offline.cues.size(); ++i) {
			const Cue &x = offline.cues[i], &y = live.plan().cues[i];
			same = x.tick == y.tick && x.group == y.group && x.seed == y.seed && x.rate == y.rate;
		}
		for (size_t i = 0; same && i < offline.music.size(); ++i) {
			same = offline.music[i].sample == live.plan().music[i].sample && offline.music[i].layer == live.plan().music[i].layer;
		}
		CHECK(same, "%s: live plan differs from offline plan", mc.name);

		// Impact sounds (collisions, bumps, landed dashes) stay within the per-second budget.
		std::vector<uint32_t> impacts;
		size_t charged = 0, whooshes = 0;
		for (const Cue& c : offline.cues) {
			if (c.group == "hit_light" || c.group == "hit_heavy" || c.group == "hit_charge" || c.group == "wall" ||
					c.group == "bumper")
				impacts.push_back(c.tick);
			charged += c.group == "hit_charge";
			whooshes += c.group == "whoosh";
		}
		size_t worst = 0;
		for (size_t i = 0, j = 0; i < impacts.size(); ++i) {
			while (impacts[i] - impacts[j] >= 60) ++j;
			worst = std::max(worst, i - j + 1);
		}
		CHECK(worst <= 8, "%s: %zu impact sounds in one second", mc.name, worst);
		std::printf("%-14s impacts %zu (max %zu/s), landed dashes %zu, whooshes %zu\n", mc.name, impacts.size(), worst,
				charged, whooshes);

		MixStats stats;
		MixSettings st;
		std::vector<int16_t> pcm = render(bank, offline, static_cast<int64_t>(frames) * kSamplesPerTick, st, &stats);
		CHECK(pcm.size() == static_cast<size_t>(frames) * kSamplesPerTick * 2, "%s length", mc.name);
		CHECK(stats.cues_missing == 0, "%s: %d cues without a clip", mc.name, stats.cues_missing);
		CHECK(std::fabs(stats.lufs_after - st.target_lufs) < 1.0, "%s: %.2f LUFS", mc.name, stats.lufs_after);
		CHECK(stats.peak_db <= -0.99, "%s: peak %.2f", mc.name, stats.peak_db);
		std::printf("%-14s %5.1f s  %3zu cues  %.1f -> %.1f LUFS  peak %.2f dBFS  limiter %.0f ms\n", mc.name,
				frames / 60.0, offline.cues.size(), stats.lufs_before, stats.lufs_after, stats.peak_db, stats.limited_ms);
		if (out_dir) {
			std::vector<uint8_t> wav = make_wav(pcm, 2, kSampleRate);
			std::ofstream f(std::string(out_dir) + "/" + mc.name + ".wav", std::ios::binary);
			f.write(reinterpret_cast<const char*>(wav.data()), static_cast<std::streamsize>(wav.size()));
		}
	}
}

int main(int argc, char** argv) {
	test_sync();
	test_loudness();
	test_limiter();
	test_countdown_and_music();
	Bank bank;
	CHECK(load_bank(bank), "clip bank in %s", ARENA_AUDIO_DIR);
	for (const char* g : { "music_pre", "music_base", "music_tension", "music_climax", "jingle_victory", "hit_light",
				 "hit_heavy", "wall", "bumper", "poof", "fall", "elim", "freeze", "countdown", "go", "red", "green",
				 "finish_2", "finish_3", "hit_charge", "whoosh" }) {
		CHECK(bank.variants(g) > 0, "group %s missing", g);
	}
	test_matches(bank, argc > 1 ? argv[1] : nullptr);
	if (failures) {
		std::printf("%d failure(s)\n", failures);
		return 1;
	}
	std::printf("audio tests passed\n");
	return 0;
}
