#pragma once

#include "audio_mixer.h"
#include "audio_plan.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <memory>

namespace godot {

// The match's sound, for Godot. Wraps the planner and the offline mixer (audio_plan.h,
// audio_mixer.h):
//   - render(): the whole audio track of an exported video, from the match's event log, as 16-bit
//     stereo PCM at 48 kHz, sample-exact with the frames (tick t starts at sample t * 800).
//   - begin_live() / feed_live(): the same plan, built incrementally while the match plays on
//     screen, so the preview triggers the same sounds on the same ticks.
class MatchAudio : public RefCounted {
	GDCLASS(MatchAudio, RefCounted)

public:
	MatchAudio();
	~MatchAudio() override;

	// Loads every clip listed in the manifest (default res://audio/bank.json).
	bool load_bank(const String& manifest_path);
	bool is_bank_loaded() const;

	// Offline: plan + mix `frames` video frames. `config` is the match config Dictionary (mode,
	// competitors, arena.obstacles), `events` the full log from ArenaSim.get_events_since(0).
	PackedByteArray render(const Dictionary& config, const Array& events, int64_t frames);
	Dictionary get_last_stats() const;
	// Mix options from the video preset's "audio" block: {music: "default"|"none", musicVolume,
	// eventSounds, eventVolume} (volumes linear, 1 = default level). Applies to the next render().
	void set_mix(const Dictionary& audio);
	// The plan render() used, as {cues: [...], music: [...], ducks: [...], music_origin: int}.
	Dictionary get_last_plan() const;

	// Live preview.
	void begin_live(const Dictionary& config);
	// Feeds new events and the current tick; returns what became due since the last call:
	// {cues: [{tick, group, variant, gain_db, rate, pan}], music: [{sample, layer, gain, fade}],
	//  ducks: [{sample, depth_db, hold}]}. Cues can lie a few ticks in the future.
	Dictionary feed_live(const Array& events, int64_t tick);

	static bool save_wav(const String& path, const PackedByteArray& pcm, int channels, int sample_rate);

	int get_sample_rate() const { return arena_audio::kSampleRate; }
	int get_samples_per_tick() const { return arena_audio::kSamplesPerTick; }
	String get_last_error() const { return error_; }

protected:
	static void _bind_methods();

private:
	Dictionary cue_dict(const arena_audio::Cue& c) const;

	arena_audio::Bank bank_;
	bool bank_loaded_ = false;
	arena_audio::Plan last_plan_;
	arena_audio::MixStats last_stats_;
	arena_audio::MixSettings mix_;
	std::unique_ptr<arena_audio::Planner> live_;
	String error_;
};

} // namespace godot
