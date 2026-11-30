#pragma once

// Versioned content: Competitor, Arena, GameMode, Match and VideoPreset as JSON documents.
//
// - Every document has `schemaVersion` (file format), `id` and `version` (content version).
//   Documents point at each other by "id@version", never by copy, so an old match always finds
//   the exact competitors, arena and mode it was played with.
// - Documents are checked against the JSON Schemas in sim-core/schemas (embedded in the
//   library) and then by semantic rules the schema cannot express.
// - An arena lists the modes it supports; each one is checked against the pieces the mode
//   requires (a race needs a finish line and a spawn line).
// - A Match resolves into a MatchConfig for arena::Simulation.
//
// The library never touches the file system: callers hand it text (the CLI and tests read files,
// the GDExtension reads res:// through Godot).

#include "arena/json.h"
#include "arena/schema.h"
#include "arena/types.h"

#include <map>
#include <string>
#include <utility>
#include <vector>

namespace arena::content {

// Newest file format this build reads. Older documents are upgraded on load.
constexpr int kSchemaVersion = 1;

enum class Kind : uint8_t { Competitor = 0, Arena = 1, GameMode = 2, Match = 3, VideoPreset = 4 };
constexpr Kind kAllKinds[] = {Kind::Competitor, Kind::Arena, Kind::GameMode, Kind::Match, Kind::VideoPreset};

const char* kindName(Kind k); // the document's "type": competitor, arena, gameMode, match, videoPreset
bool kindFromName(const std::string& name, Kind& out);
const char* schemaFileFor(Kind k); // "arena.schema.json"...

struct Ref {
	std::string id;
	int version = 0; // 0 = latest
	std::string str() const;
};
// "id@3" -> {id, 3}; "id" -> {id, 0} (latest). False when malformed.
bool parseRef(const std::string& text, Ref& out);

struct Item {
	Kind kind = Kind::Competitor;
	std::string id;
	int version = 0;
	std::string name;
	std::string source; // where it was loaded from, for error messages
	json::Value doc;    // the validated (and upgraded) document
	std::string ref() const { return id + "@" + std::to_string(version); }
};

struct AddResult {
	bool ok = false;
	std::string ref; // "id@version" when ok
	std::vector<std::string> errors;
};

struct ResolvedMatch {
	MatchConfig config;
	const Item* mode = nullptr;
	const Item* arena = nullptr;
	const Item* videoPreset = nullptr;
	std::vector<const Item*> competitors;
	std::vector<std::string> errors;
	bool ok() const { return errors.empty(); }
};

// Pieces a template cannot run without. A GameMode's `requires` must include them.
std::vector<std::string> templateRequires(ModeKind kind);
bool templateFromName(const std::string& name, ModeKind& out);
const char* templateName(ModeKind kind);

// Piece kinds present in an arena document, sorted and without repeats ("bumper", "finish"...).
std::vector<std::string> piecesOf(const json::Value& arenaDoc);

// "#e5484d" -> 0xe5484dff. False when malformed.
bool parseColor(const std::string& text, uint32_t& rgba);

class Library {
public:
	Library();

	// Validates and stores one document. Adding the same id@version twice is an error unless the
	// documents are identical (content versions are immutable).
	AddResult add(const std::string& jsonText, const std::string& source = "");
	AddResult addDocument(json::Value doc, const std::string& source = "");

	// Schema + semantic checks of one document, without storing it (for editors before saving).
	std::vector<std::string> validate(const json::Value& doc) const;

	// Checks references between the stored documents: modes listed by arenas, the items every
	// match points at. Call after loading everything. Empty = consistent.
	std::vector<std::string> check() const;

	// ref: "id@version", or "id" for the latest version.
	const Item* find(Kind kind, const std::string& ref) const;
	// Latest version of each id (or every version), sorted by id then version.
	std::vector<const Item*> list(Kind kind, bool allVersions = false) const;
	size_t size() const;

	// What the arena lacks for the mode, e.g. {"finish"}. Empty = compatible.
	std::vector<std::string> missingPieces(const Item& arena, const Item& mode) const;
	// Modes (latest versions) whose required pieces the arena has, whether it lists them or not.
	std::vector<std::string> compatibleModes(const Item& arena) const;
	// Arenas (latest versions) that list the mode and have its pieces.
	std::vector<const Item*> arenasFor(const Item& mode) const;

	// Builds the simulation config of a Match document (stored or not).
	ResolvedMatch resolve(const json::Value& matchDoc) const;

	// A new Match document for the current engine: refs are pinned to the versions found.
	json::Value makeMatch(const std::string& id, const std::string& modeRef, const std::string& arenaRef,
	                      const std::vector<std::string>& competitorRefs, uint64_t seed,
	                      std::vector<std::string>* errors = nullptr) const;

	const schema::Registry& schemas() const { return schemas_; }

private:
	schema::Registry schemas_;
	std::map<std::pair<int, std::string>, std::map<int, Item>> items_; // (kind, id) -> version -> item

	std::vector<std::string> validateSemantics(Kind kind, const json::Value& doc) const;
	void checkParams(const Item& mode, const json::Value& params, std::vector<std::string>& errors) const;
};

// Upgrades a document to kSchemaVersion in place. False (with an error) when it was written by a
// newer app or is malformed.
bool migrate(json::Value& doc, std::string& error);

} // namespace arena::content
