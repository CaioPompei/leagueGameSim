#pragma once

// Offline mixer: renders a match's audio track from its sound plan (audio_plan.h) and the clip
// bank in app/audio, sample-exact with the video frames. Pure C++ (no Godot).
//
// Chain: SFX bus + music bus (stems looped from their origin, layer fades, ducking, music 6 dB
// under the effects) -> high-pass 90 Hz -> loudness normalisation to -14 LUFS (ITU-R BS.1770,
// gated) -> look-ahead peak limiter at -1 dBFS -> 16-bit PCM.

#include "audio_plan.h"

#include <cstddef>
#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace arena_audio {

struct Clip {
	std::vector<float> data; // interleaved
	int channels = 1;
	size_t frames() const { return channels > 0 ? data.size() / static_cast<size_t>(channels) : 0; }
};

// Parses a 16-bit PCM WAV at 48 kHz (mono or stereo). Returns false and fills `error` otherwise.
bool parse_wav(const uint8_t* bytes, size_t size, Clip& out, std::string& error);
// Writes interleaved 16-bit PCM as a WAV file image.
std::vector<uint8_t> make_wav(const std::vector<int16_t>& pcm, int channels, int sample_rate);

class Bank {
public:
	// Adds one variant to a group ("hit_light", "music_base"...).
	bool add_wav(const std::string& group, const uint8_t* bytes, size_t size, std::string& error);
	void add_clip(const std::string& group, Clip clip) { groups_[group].push_back(std::move(clip)); }
	const Clip* get(const std::string& group, uint32_t seed) const;
	int variants(const std::string& group) const;
	size_t group_count() const { return groups_.size(); }

private:
	std::map<std::string, std::vector<Clip>> groups_;
};

struct MixSettings {
	float music_db = -6.0f;      // music sits 6 dB under the effects
	float sfx_db = 0.0f;         // effects level (video preset "eventVolume")
	bool music = true;           // video preset "music": "none" turns it off
	bool sfx = true;             // video preset "eventSounds"
	float target_lufs = -14.0f;  // integrated loudness of the finished track
	float ceiling_db = -1.0f;    // sample peak ceiling of the limiter
	float max_gain_db = 18.0f;   // loudness gain is never larger than this
	float highpass_hz = 90.0f;
	bool normalize = true;
};

struct MixStats {
	double lufs_before = -100.0; // integrated loudness before normalisation
	double lufs_after = -100.0;  // after gain and limiter
	double gain_db = 0.0;
	double peak_db = -100.0;     // after the limiter
	int cues_played = 0;
	int cues_missing = 0;        // cues whose group is not in the bank
	double limited_ms = 0.0;     // time with more than 1 dB of gain reduction
};

// Renders `frames` stereo frames (48 kHz) as interleaved int16.
std::vector<int16_t> render(const Bank& bank, const Plan& plan, int64_t frames, const MixSettings& settings,
		MixStats* stats = nullptr);

// Integrated loudness (LUFS, BS.1770-4 with absolute and relative gates) of interleaved stereo.
double integrated_lufs(const float* stereo, int64_t frames);

} // namespace arena_audio
