#pragma once

// Turns a match's event log into a sound plan: which sound effect plays on which tick, and how
// the music stems fade in and out. Pure C++ (no Godot), shared by the offline mixer that builds
// the MP4's audio track and by the live preview, so both play the same sounds at the same ticks.
//
// Timing: one sim tick is exactly 800 samples at 48 kHz (48000 / 60), so an event on tick t
// starts at sample t * 800 of the video's audio track, which is the first sample of the video
// frame that shows tick t.

#include "arena/types.h"

#include <cstdint>
#include <deque>
#include <string>
#include <vector>

namespace arena_audio {

constexpr int kSampleRate = 48000;
constexpr int kSamplesPerTick = kSampleRate / arena::kTicksPerSecond; // 800
static_assert(kSampleRate % arena::kTicksPerSecond == 0, "ticks must land on whole samples");

// Music grid of the stems in app/audio/music (see tools/audio/generate_audio.py).
constexpr int64_t kBeatSamples = 23226; // 124 BPM
constexpr int64_t kBarSamples = kBeatSamples * 4;

enum Layer : int {
	LAYER_PRE = 0,     // before the start: pad + agogô (loop origin: sample 0)
	LAYER_BASE = 1,    // drums + bass (loop origin: the GO tick)
	LAYER_TENSION = 2, // 16th hats, minor stabs, riser
	LAYER_CLIMAX = 3,  // brass, lead, doubled claps
	LAYER_BUS = 4,     // whole music bus (red light dip, stop on victory)
	LAYER_COUNT = 5,
};

const char* layer_group(int layer); // bank group of a stem ("music_base"...), nullptr for the bus

// A one-shot sound. The bank group has one or more recorded variants; the variant used is
// `seed % variant_count`, so it is the same in the preview and in the video.
struct Cue {
	uint32_t tick = 0;
	std::string group;
	uint32_t seed = 0;
	float gain_db = 0.0f;
	float rate = 1.0f; // playback speed (pitch), 1 = original
	float pan = 0.0f;  // -1 left .. 1 right
	bool voice = false; // a competitor's voice: optional, a missing bank is not an error
};

// From `sample`, the layer's gain goes linearly to `gain` over `fade` samples.
struct MusicCue {
	int64_t sample = 0;
	int layer = LAYER_BASE;
	float gain = 1.0f;
	int64_t fade = 0;
};

// Ducks the music by `depth_db` for `hold` samples (20 ms in, 150 ms out).
struct Duck {
	int64_t sample = 0;
	float depth_db = -4.0f;
	int64_t hold = 0;
};

// A competitor's signature voice: non-verbal sounds (syllables, beeps, grunts) from its own bank
// groups, named "voice_<bank>_<kind>" (kind: taunt, react, cheer, hurt, ko). Pitch is applied as
// the playback rate; mood bends it (anger: lower, fear: higher). Empty bank = silent competitor.
// The planner already emits these cues; the banks themselves are not made yet.
struct VoiceProfile {
	std::string bank;
	float pitch = 1.0f; // playback rate multiplier
	float speed = 1.0f; // reserved for time-stretching syllables (not applied yet)
};

enum class Mood : uint8_t { Neutral = 0, Happy = 1, Angry = 2, Scared = 3 };

struct MatchInfo {
	arena::ModeKind mode = arena::ModeKind::Race;
	int competitors = 2;
	std::vector<arena::ObstacleKind> obstacles;
	std::vector<VoiceProfile> voices; // per competitor, optional
};

struct Plan {
	std::vector<Cue> cues;
	std::vector<MusicCue> music;
	std::vector<Duck> ducks;
	int64_t music_origin = -1; // sample where the base/tension/climax loops start (the GO tick)
};

// Feed events in log order (and call advance() as time passes) to grow the plan. Every output
// depends only on the events and the ticks, never on wall-clock time.
class Planner {
public:
	explicit Planner(const MatchInfo& info);

	// Appends what `e` triggers to the plan. Cues may be scheduled a little ahead of e.tick
	// (countdown blips, the POOF at the end of a fall), never before it.
	void feed(const arena::Event& e);
	// Time-driven changes (the tension layer enters 8 bars after GO). Call with the current tick.
	void advance(uint32_t tick);

	const Plan& plan() const { return plan_; }
	Plan& plan() { return plan_; }

	// Indices into plan().cues / music / ducks that the live preview has not consumed yet.
	size_t cue_cursor = 0;
	size_t music_cursor = 0;
	size_t duck_cursor = 0;

private:
	void cue(uint32_t tick, const char* group, float gain_db, float pitch_var, uint32_t salt, int who = -1);
	void voice(uint32_t tick, int who, const char* kind, Mood mood);
	void layer(int64_t sample, int layer, float gain, int64_t fade);
	bool impact_allowed(uint32_t tick, size_t budget);
	void start_music(uint32_t tick);
	void set_tension(int64_t sample);
	void set_climax(int64_t sample);
	void stop_music(uint32_t tick);
	int64_t next_bar(int64_t sample) const;
	void update_intensity(uint32_t tick);

	MatchInfo info_;
	Plan plan_;
	std::vector<uint8_t> frozen_;
	int active_ = 0;
	int finished_ = 0;
	bool started_ = false;
	bool tension_ = false;
	bool climax_ = false;
	bool stopped_ = false;
	bool red_ = false;
	uint32_t last_light_ = 0;
	uint32_t last_heavy_ = 0;
	uint32_t last_bump_ = 0;
	uint32_t last_duck_ = 0;
	bool any_light_ = false, any_heavy_ = false, any_bump_ = false, any_duck_ = false;
	uint32_t last_dash_ = 0;
	bool any_dash_ = false;
	std::deque<uint32_t> recent_impacts_;
};

// Plans a whole match from its complete event log, up to `end_tick`.
Plan plan_match(const MatchInfo& info, const std::vector<arena::Event>& events, uint32_t end_tick);

uint32_t hash32(uint32_t a, uint32_t b, uint32_t c = 0, uint32_t d = 0);

} // namespace arena_audio
