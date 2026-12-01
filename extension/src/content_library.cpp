#include "content_library.h"

#include <godot_cpp/classes/dir_access.hpp>
#include <godot_cpp/classes/file_access.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cmath>
#include <vector>

using namespace godot;
namespace content = arena::content;
namespace json = arena::json;

namespace {

std::string to_std(const String& s) { return std::string(s.utf8().get_data()); }
String to_godot(const std::string& s) { return String::utf8(s.c_str(), static_cast<int>(s.size())); }

PackedStringArray to_packed(const std::vector<std::string>& v) {
	PackedStringArray out;
	for (const auto& s : v) out.push_back(to_godot(s));
	return out;
}

bool kind_of(const String& type, content::Kind& kind) {
	if (content::kindFromName(to_std(type), kind)) return true;
	UtilityFunctions::push_error("ContentLibrary: unknown type \"", type,
	                             "\" (competitor, arena, gameMode, match, videoPreset)");
	return false;
}

Dictionary result_dict(const content::AddResult& r) {
	Dictionary d;
	d["ok"] = r.ok;
	d["ref"] = to_godot(r.ref);
	d["errors"] = to_packed(r.errors);
	return d;
}

String hex_color(uint32_t rgba) {
	char buf[10];
	std::snprintf(buf, sizeof(buf), "#%06x", static_cast<unsigned>(rgba >> 8));
	return String(buf);
}

} // namespace

namespace godot {

Variant json_to_variant(const json::Value& v) {
	switch (v.type()) {
	case json::Value::Type::Null: return Variant();
	case json::Value::Type::Bool: return v.asBool();
	case json::Value::Type::Number:
		if (v.isInteger()) return static_cast<int64_t>(v.asNumber());
		return v.asNumber();
	case json::Value::Type::String: return to_godot(v.asString());
	case json::Value::Type::Array: {
		Array a;
		for (const auto& item : v.items()) a.push_back(json_to_variant(item));
		return a;
	}
	case json::Value::Type::Object: {
		Dictionary d;
		for (const auto& m : v.members()) d[to_godot(m.first)] = json_to_variant(m.second);
		return d;
	}
	}
	return Variant();
}

json::Value variant_to_json(const Variant& v) {
	switch (v.get_type()) {
	case Variant::NIL: return json::Value();
	case Variant::BOOL: return json::Value(static_cast<bool>(v));
	case Variant::INT: return json::Value(static_cast<int64_t>(v));
	case Variant::FLOAT: return json::Value(static_cast<double>(v));
	case Variant::STRING:
	case Variant::STRING_NAME:
	case Variant::NODE_PATH: return json::Value(to_std(String(v)));
	case Variant::DICTIONARY: {
		Dictionary d = v;
		json::Value out = json::Value::object();
		Array keys = d.keys();
		for (int64_t i = 0; i < keys.size(); ++i) out.set(to_std(String(keys[i])), variant_to_json(d[keys[i]]));
		return out;
	}
	case Variant::ARRAY:
	case Variant::PACKED_STRING_ARRAY:
	case Variant::PACKED_INT32_ARRAY:
	case Variant::PACKED_INT64_ARRAY:
	case Variant::PACKED_FLOAT32_ARRAY:
	case Variant::PACKED_FLOAT64_ARRAY: {
		Array a = v;
		json::Value out = json::Value::array();
		for (int64_t i = 0; i < a.size(); ++i) out.push(variant_to_json(a[i]));
		return out;
	}
	default: return json::Value(to_std(v.stringify()));
	}
}

// ------------------------------------------------------------------ loading
void ContentLibrary::load_dir(const String& root, const String& rel, int& loaded) {
	const String path = rel.is_empty() ? root : root.path_join(rel);
	Ref<DirAccess> dir = DirAccess::open(path);
	if (dir.is_null()) {
		errors_.push_back(path + String(": cannot open folder"));
		return;
	}
	PackedStringArray files = dir->get_files();
	PackedStringArray dirs = dir->get_directories();
	files.sort(); // stable order, whatever the platform lists
	dirs.sort();
	for (int64_t i = 0; i < files.size(); ++i) {
		const String name = files[i];
		if (name.get_extension() != "json") continue;
		const String file_rel = rel.is_empty() ? name : rel.path_join(name);
		Ref<FileAccess> f = FileAccess::open(root.path_join(file_rel), FileAccess::READ);
		if (f.is_null()) {
			errors_.push_back(file_rel + String(": cannot read"));
			continue;
		}
		content::AddResult r = lib_.add(to_std(f->get_as_text()), to_std(file_rel));
		if (r.ok) ++loaded;
		for (const auto& e : r.errors) errors_.push_back(to_godot(e));
	}
	for (int64_t i = 0; i < dirs.size(); ++i) {
		const String name = dirs[i];
		if (name.begins_with(".")) continue;
		load_dir(root, rel.is_empty() ? name : rel.path_join(name), loaded);
	}
}

int ContentLibrary::load_folder(const String& path) {
	int loaded = 0;
	load_dir(path, String(), loaded);
	for (const auto& e : lib_.check()) errors_.push_back(to_godot(e));
	for (int64_t i = 0; i < errors_.size(); ++i) UtilityFunctions::push_warning("ContentLibrary: ", errors_[i]);
	return loaded;
}

Dictionary ContentLibrary::add_json(const String& text, const String& source) {
	return result_dict(lib_.add(to_std(text), to_std(source)));
}

Dictionary ContentLibrary::add(const Dictionary& doc, const String& source) {
	return result_dict(lib_.addDocument(variant_to_json(doc), to_std(source)));
}

PackedStringArray ContentLibrary::validate(const Dictionary& doc) const {
	return to_packed(lib_.validate(variant_to_json(doc)));
}

PackedStringArray ContentLibrary::check() const { return to_packed(lib_.check()); }
PackedStringArray ContentLibrary::get_errors() const { return errors_; }
void ContentLibrary::clear_errors() { errors_.clear(); }
int ContentLibrary::get_count() const { return static_cast<int>(lib_.size()); }

// ------------------------------------------------------------------ lookups
Array ContentLibrary::list(const String& type, bool all_versions) const {
	Array out;
	content::Kind kind;
	if (!kind_of(type, kind)) return out;
	for (const content::Item* item : lib_.list(kind, all_versions)) {
		Dictionary d;
		d["type"] = type;
		d["ref"] = to_godot(item->ref());
		d["id"] = to_godot(item->id);
		d["version"] = item->version;
		d["name"] = to_godot(item->name);
		d["source"] = to_godot(item->source);
		d["doc"] = json_to_variant(item->doc);
		out.push_back(d);
	}
	return out;
}

Dictionary ContentLibrary::get_item(const String& type, const String& ref) const {
	content::Kind kind;
	if (!kind_of(type, kind)) return Dictionary();
	const content::Item* item = lib_.find(kind, to_std(ref));
	return item ? Dictionary(json_to_variant(item->doc)) : Dictionary();
}

bool ContentLibrary::has_item(const String& type, const String& ref) const {
	content::Kind kind;
	return kind_of(type, kind) && lib_.find(kind, to_std(ref)) != nullptr;
}

// ------------------------------------------------------------------ arenas and modes
PackedStringArray ContentLibrary::get_pieces(const String& arena_ref) const {
	const content::Item* arena = lib_.find(content::Kind::Arena, to_std(arena_ref));
	return arena ? to_packed(content::piecesOf(arena->doc)) : PackedStringArray();
}

PackedStringArray ContentLibrary::missing_pieces(const String& arena_ref, const String& mode_ref) const {
	const content::Item* arena = lib_.find(content::Kind::Arena, to_std(arena_ref));
	const content::Item* mode = lib_.find(content::Kind::GameMode, to_std(mode_ref));
	if (!arena || !mode) return PackedStringArray();
	return to_packed(lib_.missingPieces(*arena, *mode));
}

PackedStringArray ContentLibrary::compatible_modes(const String& arena_ref) const {
	const content::Item* arena = lib_.find(content::Kind::Arena, to_std(arena_ref));
	return arena ? to_packed(lib_.compatibleModes(*arena)) : PackedStringArray();
}

PackedStringArray ContentLibrary::arenas_for_mode(const String& mode_ref) const {
	PackedStringArray out;
	const content::Item* mode = lib_.find(content::Kind::GameMode, to_std(mode_ref));
	if (!mode) return out;
	for (const content::Item* a : lib_.arenasFor(*mode)) out.push_back(to_godot(a->ref()));
	return out;
}

// ------------------------------------------------------------------ matches
Dictionary ContentLibrary::make_match(const String& mode_ref, const String& arena_ref,
                                      const PackedStringArray& competitor_refs, int64_t seed, const String& id) const {
	std::vector<std::string> refs;
	for (int64_t i = 0; i < competitor_refs.size(); ++i) refs.push_back(to_std(competitor_refs[i]));
	std::vector<std::string> errors;
	json::Value doc = lib_.makeMatch(to_std(id.is_empty() ? String("match") : id), to_std(mode_ref),
	                                 to_std(arena_ref), refs, static_cast<uint64_t>(seed), &errors);
	for (const auto& e : errors) UtilityFunctions::push_error("ContentLibrary.make_match: ", to_godot(e));
	return json_to_variant(doc);
}

// The config Dictionary ArenaSim.setup() takes, in the same shape the app's renderer reads
// (mode.start_y, mode.finish_y and mode.platform_radius included), plus the documents it came
// from for the overlay. "errors" is empty when the match resolved.
Dictionary ContentLibrary::resolve_match(const Dictionary& match) const {
	Dictionary out;
	json::Value doc = variant_to_json(match);
	content::ResolvedMatch r = lib_.resolve(doc);
	out["errors"] = to_packed(r.errors);
	if (!r.ok()) return out;
	const arena::MatchConfig& cfg = r.config;
	const json::Value& modeDoc = r.mode->doc;

	out["seed"] = static_cast<int64_t>(cfg.seed);
	out["engine_version"] = static_cast<int64_t>(arena::kEngineVersion);
	out["match"] = match;
	out["mode_id"] = to_godot(r.mode->id);
	out["title"] = to_godot(modeDoc["title"].asString(r.mode->name));
	out["subtitle"] = to_godot(modeDoc["subtitle"].asString(""));
	out["rules_card"] = to_godot(modeDoc["rulesCard"].asString(""));
	out["meta"] = json_to_variant(doc["meta"]);
	out["video_preset"] = r.videoPreset ? json_to_variant(r.videoPreset->doc) : Variant(Dictionary());

	Dictionary a;
	a["id"] = to_godot(r.arena->id);
	a["ref"] = to_godot(r.arena->ref());
	a["name"] = to_godot(r.arena->name);
	a["width"] = cfg.arena.width;
	a["height"] = cfg.arena.height;
	a["view"] = cfg.arena.view == arena::ViewKind::Side ? "side" : "top";
	a["gravity"] = cfg.arena.gravity;
	a["walls"] = cfg.arena.walls;
	a["decor"] = json_to_variant(r.arena->doc["decor"]);
	Array obstacles;
	for (const arena::ObstacleDef& o : cfg.arena.obstacles) {
		Dictionary d;
		d["kind"] = o.kind == arena::ObstacleKind::Bumper ? "bumper" : o.kind == arena::ObstacleKind::Spinner ? "spinner" : "wall";
		d["x"] = o.x;
		d["y"] = o.y;
		d["w"] = o.w;
		d["h"] = o.h;
		d["radius"] = o.radius;
		d["angle"] = o.angle;
		d["spin"] = o.spin;
		d["bounce"] = o.bounce;
		d["strength"] = o.strength;
		obstacles.push_back(d);
	}
	a["obstacles"] = obstacles;

	Dictionary m;
	m["id"] = to_godot(r.mode->id);
	m["ref"] = to_godot(r.mode->ref());
	m["kind"] = content::templateName(cfg.mode.kind);
	m["ai"] = cfg.mode.aiEnabled;
	m["countdown"] = cfg.mode.countdownSeconds;
	m["max_seconds"] = cfg.mode.maxSeconds;
	m["celebration"] = cfg.mode.celebrationSeconds;
	m["settle"] = cfg.mode.settleSeconds;
	m["green_min"] = cfg.mode.greenMin;
	m["green_max"] = cfg.mode.greenMax;
	m["red_min"] = cfg.mode.redMin;
	m["red_max"] = cfg.mode.redMax;
	m["move_tolerance"] = cfg.mode.moveTolerance;
	m["red_grace"] = cfg.mode.redGrace;
	m["min_platform_radius"] = cfg.mode.minPlatformRadius;
	m["shrink_start"] = cfg.mode.shrinkStartSeconds;
	if (cfg.arena.spawn.present) {
		Dictionary s;
		s["y"] = cfg.arena.spawn.y;
		s["margin"] = cfg.arena.spawn.margin;
		a["spawn"] = s;
		m["start_y"] = cfg.arena.spawn.y;
	}
	if (cfg.arena.finish.present) {
		Dictionary f;
		f["y"] = cfg.arena.finish.y;
		a["finish"] = f;
		m["finish_y"] = cfg.arena.finish.y;
	}
	if (cfg.arena.platform.present) {
		Dictionary p;
		p["x"] = cfg.arena.platform.x;
		p["y"] = cfg.arena.platform.y;
		p["radius"] = cfg.arena.platform.radius;
		a["platform"] = p;
		m["platform_radius"] = cfg.arena.platform.radius;
	}
	out["arena"] = a;
	out["mode"] = m;

	Array comps;
	for (size_t i = 0; i < cfg.competitors.size(); ++i) {
		const arena::CompetitorDef& c = cfg.competitors[i];
		const json::Value& cdoc = r.competitors[i]->doc;
		Dictionary d;
		d["id"] = to_godot(c.id);
		d["ref"] = to_godot(r.competitors[i]->ref());
		d["name"] = to_godot(c.name);
		d["color"] = hex_color(c.color);
		d["shape"] = to_godot(cdoc["look"]["shape"].asString("circle"));
		d["look"] = json_to_variant(cdoc["look"]);
		d["size"] = c.size;
		d["density"] = c.density;
		d["bounce"] = c.bounce;
		d["friction"] = c.friction;
		d["speed"] = c.speed;
		d["accel"] = c.accel;
		if (c.team >= 0) d["team"] = c.team;
		Dictionary p;
		p["aggression"] = c.personality.aggression;
		p["caution"] = c.personality.caution;
		p["reaction"] = c.personality.reaction;
		p["chaos"] = c.personality.chaos;
		p["greed"] = c.personality.greed;
		d["personality"] = p;
		d["character"] = json_to_variant(cdoc["character"]);
		comps.push_back(d);
	}
	out["competitors"] = comps;
	return out;
}

// ------------------------------------------------------------------ formats
String ContentLibrary::to_json(const Dictionary& doc) const { return to_godot(json::dump(variant_to_json(doc), 2)); }

Dictionary ContentLibrary::parse_json(const String& text) const {
	json::Value v;
	json::ParseError err;
	if (!json::parse(to_std(text), v, &err)) {
		UtilityFunctions::push_error("ContentLibrary.parse_json: ", to_godot(err.str()));
		return Dictionary();
	}
	return v.isObject() ? Dictionary(json_to_variant(v)) : Dictionary();
}

String ContentLibrary::get_schema(const String& type) const {
	content::Kind kind;
	if (!kind_of(type, kind)) return String();
	const json::Value* s = lib_.schemas().get(content::schemaFileFor(kind));
	return s ? to_godot(json::dump(*s, 2)) : String();
}

int ContentLibrary::get_schema_version() const { return content::kSchemaVersion; }
int ContentLibrary::get_engine_version() const { return static_cast<int>(arena::kEngineVersion); }

void ContentLibrary::_bind_methods() {
	ClassDB::bind_method(D_METHOD("load_folder", "path"), &ContentLibrary::load_folder, DEFVAL("res://content"));
	ClassDB::bind_method(D_METHOD("add_json", "text", "source"), &ContentLibrary::add_json, DEFVAL(""));
	ClassDB::bind_method(D_METHOD("add", "doc", "source"), &ContentLibrary::add, DEFVAL(""));
	ClassDB::bind_method(D_METHOD("validate", "doc"), &ContentLibrary::validate);
	ClassDB::bind_method(D_METHOD("check"), &ContentLibrary::check);
	ClassDB::bind_method(D_METHOD("get_errors"), &ContentLibrary::get_errors);
	ClassDB::bind_method(D_METHOD("clear_errors"), &ContentLibrary::clear_errors);
	ClassDB::bind_method(D_METHOD("get_count"), &ContentLibrary::get_count);
	ClassDB::bind_method(D_METHOD("list", "type", "all_versions"), &ContentLibrary::list, DEFVAL(false));
	ClassDB::bind_method(D_METHOD("get_item", "type", "ref"), &ContentLibrary::get_item);
	ClassDB::bind_method(D_METHOD("has_item", "type", "ref"), &ContentLibrary::has_item);
	ClassDB::bind_method(D_METHOD("get_pieces", "arena_ref"), &ContentLibrary::get_pieces);
	ClassDB::bind_method(D_METHOD("missing_pieces", "arena_ref", "mode_ref"), &ContentLibrary::missing_pieces);
	ClassDB::bind_method(D_METHOD("compatible_modes", "arena_ref"), &ContentLibrary::compatible_modes);
	ClassDB::bind_method(D_METHOD("arenas_for_mode", "mode_ref"), &ContentLibrary::arenas_for_mode);
	ClassDB::bind_method(D_METHOD("make_match", "mode_ref", "arena_ref", "competitor_refs", "seed", "id"),
	                     &ContentLibrary::make_match, DEFVAL("match"));
	ClassDB::bind_method(D_METHOD("resolve_match", "match"), &ContentLibrary::resolve_match);
	ClassDB::bind_method(D_METHOD("to_json", "doc"), &ContentLibrary::to_json);
	ClassDB::bind_method(D_METHOD("parse_json", "text"), &ContentLibrary::parse_json);
	ClassDB::bind_method(D_METHOD("get_schema", "type"), &ContentLibrary::get_schema);
	ClassDB::bind_method(D_METHOD("get_schema_version"), &ContentLibrary::get_schema_version);
	ClassDB::bind_method(D_METHOD("get_engine_version"), &ContentLibrary::get_engine_version);
}

} // namespace godot
