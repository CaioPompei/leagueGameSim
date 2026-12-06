#include "audio_plan.h"

#include <algorithm>
#include <cmath>

namespace arena_audio {

using arena::Event;
using arena::EventType;
using arena::ModeKind;
using arena::ObstacleKind;
using arena::Phase;

namespace {

constexpr float kLightMin = 0.8f;   // m/s: softer touches make no sound
constexpr float kHeavyMin = 3.5f;   // same threshold as the on-screen POW! words
constexpr float kBumpMin = 1.0f;
constexpr uint32_t kLightGap = 8;   // ticks between two light hits (avoids machine-gun rattles)
constexpr uint32_t kHeavyGap = 8;
constexpr uint32_t kDashGap = 10;
// Impact budget per second (collisions + bumps), so a crowded arena never turns into noise:
// at most kImpactBudget in any 60-tick window, light hits only while under kLightBudget.
constexpr size_t kImpactBudget = 5;
constexpr size_t kLightBudget = 3;
constexpr uint32_t kBumpGap = 4;
constexpr uint32_t kFallTicks = 42; // arena_view's fall animation (0.7 s), the POOF lands after it
constexpr int64_t kFadeShort = kSampleRate * 60 / 1000;  // 60 ms
constexpr int64_t kFadeBeat = kBeatSamples;

float clamp01(float v) { return v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v); }

} // namespace

const char* layer_group(int layer) {
	switch (layer) {
	case LAYER_PRE: return "music_pre";
	case LAYER_BASE: return "music_base";
	case LAYER_TENSION: return "music_tension";
	case LAYER_CLIMAX: return "music_climax";
	default: return nullptr;
	}
}

uint32_t hash32(uint32_t a, uint32_t b, uint32_t c, uint32_t d) {
	// FNV-1a over the four words, then a murmur-style finaliser.
	uint32_t h = 2166136261u;
	for (uint32_t v : { a, b, c, d }) {
		for (int i = 0; i < 4; ++i) {
			h ^= (v >> (i * 8)) & 0xffu;
			h *= 16777619u;
		}
	}
	h ^= h >> 16;
	h *= 0x85ebca6bu;
	h ^= h >> 13;
	h *= 0xc2b2ae35u;
	h ^= h >> 16;
	return h;
}

Planner::Planner(const MatchInfo& info) : info_(info) {
	frozen_.assign(static_cast<size_t>(std::max(info.competitors, 0)), 0);
	active_ = info.competitors;
	// Pre-start bed from the first sample.
	layer(0, LAYER_BUS, 1.0f, 0);
	layer(0, LAYER_PRE, 1.0f, 0);
}

void Planner::cue(uint32_t tick, const char* group, float gain_db, float pitch_var, uint32_t salt, int who) {
	const uint32_t h = hash32(tick, salt, static_cast<uint32_t>(who + 1), static_cast<uint32_t>(plan_.cues.size()));
	const float u1 = static_cast<float>((h >> 8) & 0xffff) / 65535.0f * 2.0f - 1.0f;
	const float u2 = static_cast<float>(hash32(h, 7) & 0xffff) / 65535.0f * 2.0f - 1.0f;
	Cue c;
	c.tick = tick;
	c.group = group;
	c.seed = h >> 3;
	c.rate = 1.0f + pitch_var * u1;
	c.gain_db = gain_db + (pitch_var > 0.0f ? 1.5f * u2 : 0.0f);
	// A fixed, gentle stereo spot per competitor (positions are not in the log).
	c.pan = who >= 0 ? (static_cast<float>(who % 5) - 2.0f) * 0.12f : 0.0f;
	plan_.cues.push_back(c);
}

void Planner::voice(uint32_t tick, int who, const char* kind, Mood mood) {
	if (who < 0 || static_cast<size_t>(who) >= info_.voices.size()) return;
	const VoiceProfile& v = info_.voices[static_cast<size_t>(who)];
	if (v.bank.empty()) return;
	const std::string group = "voice_" + v.bank + "_" + kind;
	cue(tick, group.c_str(), -6.0f, 0.04f, 500, who);
	Cue& c = plan_.cues.back();
	const float mood_rate = mood == Mood::Angry ? 0.88f : mood == Mood::Scared ? 1.15f : mood == Mood::Happy ? 1.05f : 1.0f;
	c.rate *= v.pitch * mood_rate;
	c.voice = true;
}

bool Planner::impact_allowed(uint32_t tick, size_t budget) {
	while (!recent_impacts_.empty() && tick - recent_impacts_.front() >= static_cast<uint32_t>(arena::kTicksPerSecond))
		recent_impacts_.pop_front();
	if (recent_impacts_.size() >= budget) return false;
	recent_impacts_.push_back(tick);
	return true;
}

void Planner::layer(int64_t sample, int l, float gain, int64_t fade) {
	plan_.music.push_back({ sample, l, gain, fade });
}

int64_t Planner::next_bar(int64_t sample) const {
	if (plan_.music_origin < 0) return sample;
	const int64_t rel = sample - plan_.music_origin;
	const int64_t bars = (rel + kBarSamples - 1) / kBarSamples;
	return plan_.music_origin + bars * kBarSamples;
}

void Planner::start_music(uint32_t tick) {
	started_ = true;
	const int64_t s = static_cast<int64_t>(tick) * kSamplesPerTick;
	plan_.music_origin = s;
	layer(s, LAYER_PRE, 0.0f, kFadeBeat);
	layer(s, LAYER_BASE, 1.0f, 0);
}

void Planner::set_tension(int64_t sample) {
	if (tension_ || stopped_ || !started_) return;
	tension_ = true;
	layer(sample, LAYER_TENSION, 1.0f, kFadeShort);
}

void Planner::set_climax(int64_t sample) {
	if (climax_ || stopped_ || !started_) return;
	set_tension(sample);
	climax_ = true;
	layer(sample, LAYER_CLIMAX, 1.0f, kFadeShort);
}

void Planner::stop_music(uint32_t tick) {
	if (stopped_) return;
	stopped_ = true;
	const int64_t s = static_cast<int64_t>(tick) * kSamplesPerTick;
	layer(s, LAYER_BUS, 0.0f, kSampleRate * 150 / 1000);
}

void Planner::update_intensity(uint32_t tick) {
	if (!started_ || stopped_) return;
	const int n = info_.competitors;
	const int64_t at = next_bar(static_cast<int64_t>(tick) * kSamplesPerTick);
	// Climax: the last three standing, or somebody already crossed the line.
	const int climax_at = std::max(1, std::min(3, n - 1));
	if (active_ <= climax_at || finished_ > 0) {
		set_climax(at);
	} else if (active_ * 2 <= n) {
		set_tension(at);
	}
}

void Planner::advance(uint32_t tick) {
	if (!started_ || stopped_ || tension_) return;
	const int64_t due = plan_.music_origin + 8 * kBarSamples;
	if (static_cast<int64_t>(tick) * kSamplesPerTick >= due) set_tension(due);
}

void Planner::feed(const Event& e) {
	advance(e.tick);
	const uint32_t t = e.tick;
	const int a = e.a;
	switch (e.type) {
	case EventType::PhaseChange: {
		const Phase p = static_cast<Phase>(e.extra);
		if (p == Phase::Countdown) {
			// One blip per number on screen (ceil of the seconds left), like match.gd shows them.
			const float secs = e.value > 0.0f ? e.value : 0.0f;
			const int numbers = static_cast<int>(std::ceil(secs - 1e-4f));
			for (int k = numbers; k >= 1; --k) {
				const float at = (secs - static_cast<float>(k)) * arena::kTicksPerSecond;
				const uint32_t dt = at > 0.0f ? static_cast<uint32_t>(std::lround(at)) : 0u;
				cue(t + dt, "countdown", -3.0f, 0.0f, 100 + static_cast<uint32_t>(k));
			}
		} else if (p == Phase::Running || (p == Phase::Green && !started_)) {
			cue(t, "go", -1.0f, 0.0f, 110);
			start_music(t);
		} else if (p == Phase::Green) {
			cue(t, "green", -4.0f, 0.02f, 111);
			if (red_ && !stopped_) layer(static_cast<int64_t>(t) * kSamplesPerTick, LAYER_BUS, 1.0f, kFadeShort);
			red_ = false;
		} else if (p == Phase::Red) {
			cue(t, "red", -2.0f, 0.0f, 112);
			if (!stopped_) layer(static_cast<int64_t>(t) * kSamplesPerTick, LAYER_BUS, 0.32f, kFadeShort);
			red_ = true;
		}
		break;
	}
	case EventType::Collision: {
		const float v = e.value;
		const int dashBits = e.extra & 3;
		const bool charged = dashBits != 0;       // somebody dashed into it
		const bool shoved = (e.extra & 12) != 0;  // a shoulder check landed
		const int victim = dashBits == 1 ? e.b : dashBits == 2 ? a : -1;
		if (shoved && !charged && v >= kLightMin) {
			if ((any_heavy_ && t - last_heavy_ < kLightGap) || !impact_allowed(t, kImpactBudget + 1)) break;
			any_heavy_ = true;
			last_heavy_ = t;
			cue(t, "hit_heavy", -6.0f + 3.0f * clamp01((v - kLightMin) / 4.0f), 0.06f, 203, a);
		} else if (charged && v >= kLightMin) {
			// A dash that lands: always heard (unless two land on the same few ticks).
			if (any_heavy_ && t - last_heavy_ < 4) break;
			if (!impact_allowed(t, kImpactBudget + 2)) break;
			any_heavy_ = true;
			last_heavy_ = t;
			cue(t, "hit_charge", -2.0f + 3.0f * clamp01((v - kHeavyMin) / 5.0f), 0.05f, 202, a);
			voice(t, victim >= 0 ? victim : a, "hurt", Mood::Scared);
		} else if (v >= kHeavyMin) {
			if ((any_heavy_ && t - last_heavy_ < kHeavyGap) || !impact_allowed(t, kImpactBudget)) break;
			any_heavy_ = true;
			last_heavy_ = t;
			cue(t, "hit_heavy", -5.0f + 4.0f * clamp01((v - kHeavyMin) / 4.0f), 0.06f, 200, a);
		} else if (v >= kLightMin) {
			if ((any_light_ && t - last_light_ < kLightGap) || (any_heavy_ && t - last_heavy_ < kLightGap) ||
					!impact_allowed(t, kLightBudget))
				break;
			any_light_ = true;
			last_light_ = t;
			cue(t, "hit_light", -13.0f + 7.0f * clamp01((v - kLightMin) / (kHeavyMin - kLightMin)), 0.08f, 201, a);
		}
		break;
	}
	case EventType::Dash: {
		if (any_dash_ && t - last_dash_ < kDashGap) break;
		any_dash_ = true;
		last_dash_ = t;
		cue(t, "whoosh", -9.0f + 4.0f * clamp01((e.value - 3.0f) / 5.0f), 0.08f, 220, a);
		voice(t, a, "taunt", Mood::Angry);
		break;
	}
	case EventType::Shove: {
		if (any_dash_ && t - last_dash_ < kDashGap / 2) break;
		any_dash_ = true;
		last_dash_ = t;
		cue(t, "whoosh", -15.0f, 0.1f, 221, a);
		break;
	}
	case EventType::Block: {
		// The dasher bounces off someone who stood firm: a solid thud and a yelp from the dasher.
		if (!impact_allowed(t, kImpactBudget + 2)) break;
		any_heavy_ = true;
		last_heavy_ = t;
		cue(t, "wall", -4.0f, 0.04f, 204, a);
		voice(t, e.b, "hurt", Mood::Scared);
		break;
	}
	case EventType::Feint:
		voice(t, a, "taunt", Mood::Happy);
		break;
	case EventType::Bump: {
		const float v = e.value;
		if (v < kBumpMin || (any_bump_ && t - last_bump_ < kBumpGap) || !impact_allowed(t, kImpactBudget)) break;
		any_bump_ = true;
		last_bump_ = t;
		ObstacleKind kind = ObstacleKind::Wall;
		if (e.b >= 0 && static_cast<size_t>(e.b) < info_.obstacles.size()) kind = info_.obstacles[static_cast<size_t>(e.b)];
		const float loud = clamp01((v - kBumpMin) / 5.0f);
		if (kind == ObstacleKind::Bumper)
			cue(t, "bumper", -7.0f + 5.0f * loud, 0.06f, 210, a);
		else if (kind == ObstacleKind::Spinner)
			cue(t, "hit_heavy", -9.0f + 5.0f * loud, 0.06f, 211, a);
		else
			cue(t, "wall", -10.0f + 6.0f * loud, 0.05f, 212, a);
		break;
	}
	case EventType::Frozen:
		if (a >= 0 && static_cast<size_t>(a) < frozen_.size()) frozen_[static_cast<size_t>(a)] = 1;
		cue(t, "freeze", -3.0f, 0.03f, 300, a);
		break;
	case EventType::Eliminated: {
		const bool frozen = a >= 0 && static_cast<size_t>(a) < frozen_.size() && frozen_[static_cast<size_t>(a)];
		--active_;
		if (info_.mode == ModeKind::LastStanding) {
			cue(t, "fall", -4.0f, 0.0f, 310, a);
			cue(t + kFallTicks, "poof", -3.0f, 0.10f, 311, a);
		} else {
			cue(t, "elim", -3.0f, 0.0f, 312, a);
			if (!frozen) cue(t, "poof", -5.0f, 0.10f, 313, a);
		}
		// Spec: duck the music 4 dB for 300 ms on eliminations, at most one duck per 250 ms.
		if (!any_duck_ || t - last_duck_ >= 15) {
			plan_.ducks.push_back({ static_cast<int64_t>(t) * kSamplesPerTick, -4.0f, kSampleRate * 300 / 1000 });
			any_duck_ = true;
			last_duck_ = t;
		}
		voice(t, a, "ko", Mood::Neutral);
		update_intensity(t);
		break;
	}
	case EventType::Finished: {
		--active_;
		++finished_;
		const int place = e.extra;
		// The winner gets the fanfare instead of a bell.
		if (place == 2 || place == 3)
			cue(t, place == 2 ? "finish_2" : "finish_3", -4.0f, 0.0f, 320, a);
		else if (place > 3)
			cue(t, "finish_3", -10.0f, 0.03f, 321, a);
		update_intensity(t);
		break;
	}
	case EventType::Winner:
		stop_music(t);
		cue(t, "jingle_victory", -1.0f, 0.0f, 400);
		voice(t, a, "cheer", Mood::Happy);
		break;
	case EventType::LeadChange:
		voice(t, a, "taunt", Mood::Angry);
		break;
	// Engine v5: how competitors deal with each other. Faces and emotes carry most of it; the
	// sound only marks the push and the voice reacts.
	case EventType::Push:
		if (any_dash_ && t - last_dash_ < kDashGap / 2) break;
		any_dash_ = true;
		last_dash_ = t;
		cue(t, "whoosh", -17.0f, 0.12f, 222, a);
		voice(t, a, "taunt", Mood::Angry);
		break;
	case EventType::Grudge:
		voice(t, a, "taunt", Mood::Angry);
		break;
	case EventType::Taunt:
	case EventType::Befriend:
		voice(t, a, "cheer", Mood::Happy);
		break;
	case EventType::Panic:
		cue(t, "whoosh", -11.0f, 0.08f, 223, a);
		voice(t, a, "hurt", Mood::Scared);
		break;
	case EventType::Mourn:
		voice(t, a, "ko", Mood::Neutral);
		break;
	case EventType::Protect:
	case EventType::Separate:
	case EventType::Betray:
	case EventType::Spare:
	case EventType::MatchStart:
	case EventType::MatchEnd:
		break;
	}
}

Plan plan_match(const MatchInfo& info, const std::vector<Event>& events, uint32_t end_tick) {
	Planner p(info);
	for (const Event& e : events) {
		if (e.tick > end_tick) break;
		p.feed(e);
	}
	p.advance(end_tick);
	return p.plan();
}

} // namespace arena_audio
