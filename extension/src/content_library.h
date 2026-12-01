#pragma once

#include "arena/content.h"

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace godot {

// GDScript-facing wrapper around arena::content::Library: lists, loads and validates the JSON
// content (Competitor, Arena, GameMode, Match, VideoPreset) and turns a Match into the config
// Dictionary that ArenaSim.setup() takes.
//
//   var lib := ContentLibrary.new()
//   lib.load_folder("res://content")
//   for c in lib.list("competitor"): print(c.ref, " ", c.name)
//   var match := lib.make_match("race@1", "pista_maluca@1", ["red@1", "blue@1"], 42)
//   var sim := ArenaSim.new()
//   sim.setup_match(lib, match)
//
// Types are the documents' "type" values: competitor, arena, gameMode, match, videoPreset.
// Refs are "id@version", or "id" for the latest version.
class ContentLibrary : public RefCounted {
	GDCLASS(ContentLibrary, RefCounted)

public:
	// Loading and validation
	int load_folder(const String& path);
	Dictionary add_json(const String& text, const String& source);
	Dictionary add(const Dictionary& doc, const String& source);
	PackedStringArray validate(const Dictionary& doc) const;
	PackedStringArray check() const;
	PackedStringArray get_errors() const;
	void clear_errors();
	int get_count() const;

	// Lists and lookups
	Array list(const String& type, bool all_versions) const;
	Dictionary get_item(const String& type, const String& ref) const;
	bool has_item(const String& type, const String& ref) const;

	// Arenas and modes
	PackedStringArray get_pieces(const String& arena_ref) const;
	PackedStringArray missing_pieces(const String& arena_ref, const String& mode_ref) const;
	PackedStringArray compatible_modes(const String& arena_ref) const;
	PackedStringArray arenas_for_mode(const String& mode_ref) const;

	// Matches
	Dictionary make_match(const String& mode_ref, const String& arena_ref, const PackedStringArray& competitor_refs,
	                      int64_t seed, const String& id) const;
	Dictionary resolve_match(const Dictionary& match) const;

	// Formats
	String to_json(const Dictionary& doc) const;
	Dictionary parse_json(const String& text) const;
	String get_schema(const String& type) const;
	int get_schema_version() const;
	int get_engine_version() const;

	const arena::content::Library& library() const { return lib_; }

protected:
	static void _bind_methods();

private:
	arena::content::Library lib_;
	PackedStringArray errors_;

	void load_dir(const String& root, const String& rel, int& loaded);
};

// Conversions shared with ArenaSim.
Variant json_to_variant(const arena::json::Value& v);
arena::json::Value variant_to_json(const Variant& v);

} // namespace godot
