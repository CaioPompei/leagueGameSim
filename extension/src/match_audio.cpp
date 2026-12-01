#include "match_audio.h"

#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/classes/json.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cmath>
#include <cstring>

using namespace godot;
namespace aa = arena_audio;

namespace {

aa::MatchInfo parse_info(const Dictionary& cfg) {
	aa::MatchInfo info;
	Dictionary mode = cfg.get("mode", Dictionary());
	const String kind = mode.get("kind", "race");
	info.mode = kind == "last_standing" ? arena::ModeKind::LastStanding
	            : kind == "red_light"   ? arena::ModeKind::RedLightGreenLight
	                                    : arena::ModeKind::Race;
	Array comps = cfg.get("competitors", Array());
	info.competitors = static_cast<int>(comps.size());
	for (int64_t i = 0; i < comps.size(); ++i) {
		Dictionary c = comps[i];
		Dictionary v = c.get("voice", Dictionary());
		aa::VoiceProfile p;
		p.bank = String(v.get("bank", "")).utf8().get_data();
		p.pitch = static_cast<float>(static_cast<double>(v.get("pitch", 1.0)));
		p.speed = static_cast<float>(static_cast<double>(v.get("speed", 1.0)));
		info.voices.push_back(p);
	}
	Dictionary arena_d = cfg.get("arena", Dictionary());
	Array obs = arena_d.get("obstacles", Array());
	for (int64_t i = 0; i < obs.size(); ++i) {
		Dictionary o = obs[i];
		const String k = o.get("kind", "wall");
		info.obstacles.push_back(k == "bumper" ? arena::ObstacleKind::Bumper
		                         : k == "spinner" ? arena::ObstacleKind::Spinner
		                                          : arena::ObstacleKind::Wall);
	}
	return info;
}

arena::Event to_event(const Dictionary& d) {
	arena::Event e;
	e.tick = static_cast<uint32_t>(static_cast<int64_t>(d.get("tick", 0)));
	e.type = static_cast<arena::EventType>(static_cast<int64_t>(d.get("type", 0)));
	e.a = static_cast<int32_t>(static_cast<int64_t>(d.get("a", -1)));
	e.b = static_cast<int32_t>(static_cast<int64_t>(d.get("b", -1)));
	e.value = static_cast<float>(static_cast<double>(d.get("value", 0.0)));
	e.extra = static_cast<int32_t>(static_cast<int64_t>(d.get("extra", 0)));
	return e;
}

Dictionary music_dict(const aa::MusicCue& m) {
	Dictionary d;
	d["sample"] = m.sample;
	d["layer"] = m.layer;
	d["gain"] = m.gain;
	d["fade"] = m.fade;
	return d;
}

Dictionary duck_dict(const aa::Duck& k) {
	Dictionary d;
	d["sample"] = k.sample;
	d["depth_db"] = k.depth_db;
	d["hold"] = k.hold;
	return d;
}

} // namespace

MatchAudio::MatchAudio() = default;
MatchAudio::~MatchAudio() = default;

bool MatchAudio::load_bank(const String& manifest_path) {
	const String path = manifest_path.is_empty() ? String("res://audio/bank.json") : manifest_path;
	const String text = FileAccess::get_file_as_string(path);
	Variant parsed = JSON::parse_string(text);
	if (parsed.get_type() != Variant::DICTIONARY) {
		error_ = "cannot read " + path;
		return false;
	}
	Dictionary manifest = parsed;
	Dictionary groups = manifest.get("groups", Dictionary());
	const String dir = path.get_base_dir();
	bank_ = aa::Bank();
	Array keys = groups.keys();
	int loaded = 0;
	for (int64_t i = 0; i < keys.size(); ++i) {
		const String group = keys[i];
		Array files = groups[group];
		for (int64_t j = 0; j < files.size(); ++j) {
			const String file = dir.path_join(String(files[j]));
			PackedByteArray bytes = FileAccess::get_file_as_bytes(file);
			std::string err;
			if (bytes.is_empty() || !bank_.add_wav(group.utf8().get_data(), bytes.ptr(), static_cast<size_t>(bytes.size()), err)) {
				error_ = "cannot load " + file + (err.empty() ? String() : String(": ") + String(err.c_str()));
				UtilityFunctions::push_warning("MatchAudio: " + error_);
				continue;
			}
			++loaded;
		}
	}
	bank_loaded_ = loaded > 0;
	return bank_loaded_;
}

bool MatchAudio::is_bank_loaded() const { return bank_loaded_; }

PackedByteArray MatchAudio::render(const Dictionary& config, const Array& events, int64_t frames) {
	PackedByteArray out;
	if (frames <= 0) return out;
	std::vector<arena::Event> log;
	log.reserve(static_cast<size_t>(events.size()));
	for (int64_t i = 0; i < events.size(); ++i) log.push_back(to_event(events[i]));
	last_plan_ = aa::plan_match(parse_info(config), log, static_cast<uint32_t>(frames));
	const std::vector<int16_t> pcm = aa::render(bank_, last_plan_, frames * aa::kSamplesPerTick, mix_, &last_stats_);
	out.resize(static_cast<int64_t>(pcm.size() * 2));
	std::memcpy(out.ptrw(), pcm.data(), pcm.size() * 2);
	return out;
}

void MatchAudio::set_mix(const Dictionary& audio) {
	mix_ = aa::MixSettings();
	auto vol_db = [](double v) { return static_cast<float>(20.0 * std::log10(std::max(v, 1e-4))); };
	mix_.music = String(audio.get("music", "default")) != "none";
	mix_.sfx = static_cast<bool>(audio.get("eventSounds", true));
	// 0.7 is the presets' reference music volume: it maps to the default 6 dB under the effects.
	mix_.music_db += vol_db(static_cast<double>(audio.get("musicVolume", 0.7)) / 0.7);
	mix_.sfx_db = vol_db(static_cast<double>(audio.get("eventVolume", 1.0)));
}

Dictionary MatchAudio::get_last_stats() const {
	Dictionary d;
	d["lufs_before"] = last_stats_.lufs_before;
	d["lufs"] = last_stats_.lufs_after;
	d["gain_db"] = last_stats_.gain_db;
	d["peak_db"] = last_stats_.peak_db;
	d["cues"] = last_stats_.cues_played;
	d["cues_missing"] = last_stats_.cues_missing;
	d["limited_ms"] = last_stats_.limited_ms;
	return d;
}

Dictionary MatchAudio::cue_dict(const aa::Cue& c) const {
	Dictionary d;
	d["tick"] = static_cast<int64_t>(c.tick);
	d["group"] = String(c.group.c_str());
	const int n = bank_.variants(c.group);
	d["variant"] = n > 0 ? static_cast<int64_t>(c.seed % static_cast<uint32_t>(n)) : 0;
	d["gain_db"] = c.gain_db;
	d["rate"] = c.rate;
	d["pan"] = c.pan;
	d["voice"] = c.voice;
	return d;
}

Dictionary MatchAudio::get_last_plan() const {
	Dictionary d;
	Array cues, music, ducks;
	for (const auto& c : last_plan_.cues) cues.push_back(cue_dict(c));
	for (const auto& m : last_plan_.music) music.push_back(music_dict(m));
	for (const auto& k : last_plan_.ducks) ducks.push_back(duck_dict(k));
	d["cues"] = cues;
	d["music"] = music;
	d["ducks"] = ducks;
	d["music_origin"] = last_plan_.music_origin;
	return d;
}

void MatchAudio::begin_live(const Dictionary& config) {
	live_ = std::make_unique<aa::Planner>(parse_info(config));
}

Dictionary MatchAudio::feed_live(const Array& events, int64_t tick) {
	Dictionary d;
	Array cues, music, ducks;
	if (live_) {
		for (int64_t i = 0; i < events.size(); ++i) live_->feed(to_event(events[i]));
		live_->advance(static_cast<uint32_t>(tick < 0 ? 0 : tick));
		const aa::Plan& p = live_->plan();
		for (; live_->cue_cursor < p.cues.size(); ++live_->cue_cursor) cues.push_back(cue_dict(p.cues[live_->cue_cursor]));
		for (; live_->music_cursor < p.music.size(); ++live_->music_cursor) music.push_back(music_dict(p.music[live_->music_cursor]));
		for (; live_->duck_cursor < p.ducks.size(); ++live_->duck_cursor) ducks.push_back(duck_dict(p.ducks[live_->duck_cursor]));
		d["music_origin"] = p.music_origin;
	}
	d["cues"] = cues;
	d["music"] = music;
	d["ducks"] = ducks;
	return d;
}

bool MatchAudio::save_wav(const String& path, const PackedByteArray& pcm, int channels, int sample_rate) {
	std::vector<int16_t> samples(static_cast<size_t>(pcm.size() / 2));
	std::memcpy(samples.data(), pcm.ptr(), samples.size() * 2);
	const std::vector<uint8_t> wav = aa::make_wav(samples, channels, sample_rate);
	Ref<FileAccess> f = FileAccess::open(path, FileAccess::WRITE);
	if (f.is_null()) return false;
	PackedByteArray bytes;
	bytes.resize(static_cast<int64_t>(wav.size()));
	std::memcpy(bytes.ptrw(), wav.data(), wav.size());
	f->store_buffer(bytes);
	return true;
}

void MatchAudio::_bind_methods() {
	ClassDB::bind_method(D_METHOD("load_bank", "manifest_path"), &MatchAudio::load_bank, DEFVAL(String()));
	ClassDB::bind_method(D_METHOD("is_bank_loaded"), &MatchAudio::is_bank_loaded);
	ClassDB::bind_method(D_METHOD("render", "config", "events", "frames"), &MatchAudio::render);
	ClassDB::bind_method(D_METHOD("get_last_stats"), &MatchAudio::get_last_stats);
	ClassDB::bind_method(D_METHOD("set_mix", "audio"), &MatchAudio::set_mix);
	ClassDB::bind_method(D_METHOD("get_last_plan"), &MatchAudio::get_last_plan);
	ClassDB::bind_method(D_METHOD("begin_live", "config"), &MatchAudio::begin_live);
	ClassDB::bind_method(D_METHOD("feed_live", "events", "tick"), &MatchAudio::feed_live);
	ClassDB::bind_static_method("MatchAudio", D_METHOD("save_wav", "path", "pcm", "channels", "sample_rate"), &MatchAudio::save_wav);
	ClassDB::bind_method(D_METHOD("get_sample_rate"), &MatchAudio::get_sample_rate);
	ClassDB::bind_method(D_METHOD("get_samples_per_tick"), &MatchAudio::get_samples_per_tick);
	ClassDB::bind_method(D_METHOD("get_last_error"), &MatchAudio::get_last_error);
}
