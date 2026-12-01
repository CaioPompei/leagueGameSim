// Content library tests: JSON, schemas, versioned references, arena/mode compatibility and
// matches resolved from app/content.

#include "arena/content.h"
#include "arena/content_files.h"
#include "arena/presets.h"
#include "arena/simulation.h"
#include "check.h"
#include "../src/pattern.h"

#include <clocale>
#include <cstdlib>

#include <cstdio>
#include <filesystem>
#include <functional>
#include <string>
#include <vector>

using namespace arena;
using namespace arena::content;

namespace {

constexpr uint32_t kMaxTicks = 60u * 200u;

bool hasError(const std::vector<std::string>& errors, const std::string& needle) {
	for (const auto& e : errors)
		if (e.find(needle) != std::string::npos) return true;
	std::printf("    expected an error containing \"%s\", got:\n", needle.c_str());
	for (const auto& e : errors) std::printf("      %s\n", e.c_str());
	return false;
}

json::Value parsed(const std::string& text) {
	json::Value v;
	json::ParseError err;
	if (!json::parse(text, v, &err)) std::printf("    parse error: %s\n", err.str().c_str());
	return v;
}

Library& builtin() {
	static Library lib;
	static bool loaded = false;
	if (!loaded) {
		loaded = true;
		int n = 0;
		auto errors = loadFolder(lib, ARENA_CONTENT_DIR, &n);
		for (const auto& e : errors) std::printf("    load: %s\n", e.c_str());
		CHECK(errors.empty());
		CHECK(n >= 20);
	}
	return lib;
}

// ------------------------------------------------------------------ JSON
void testJson() {
	json::Value v = parsed(R"({"a": [1, 2.5, -0.45, 1e3], "b": {"c": "x\u00e9\n"}, "d": true, "e": null})");
	CHECK(v.isObject());
	CHECK(v["a"].size() == 4);
	CHECK(v["a"][1].asNumber() == 2.5);
	CHECK(v["a"][2].asFloat() == -0.45f);
	CHECK(v["a"][3].isInteger());
	CHECK(v["b"]["c"].asString() == "x\xc3\xa9\n");
	CHECK(v["d"].asBool());
	CHECK(v["e"].isNull());
	CHECK(v["missing"]["deeper"].isNull());

	json::Value back;
	CHECK(json::parse(json::dump(v, 2), back));
	CHECK(back == v);
	CHECK(json::formatNumber(0.45) == "0.45");
	CHECK(json::formatNumber(14.5) == "14.5");
	CHECK(json::formatNumber(12345) == "12345");

	json::ParseError err;
	json::Value bad;
	CHECK(!json::parse(R"({"a": 1, "a": 2})", bad, &err));
	CHECK(err.message.find("duplicate") != std::string::npos);
	CHECK(!json::parse("{\"a\": 1,}", bad, &err));
	CHECK(!json::parse("[1, 2", bad, &err));
	CHECK(!json::parse("01", bad, &err));
	CHECK(!json::parse("\"\\ud800\"", bad, &err));
	CHECK(json::parse("\"\\ud83d\\ude00\"", bad, &err) && bad.asString() == "\xf0\x9f\x98\x80");
}

// Numbers are parsed and printed without iostream or std::locale (see json.cpp): results must be
// the correctly rounded doubles strtod gives, and not depend on the C locale's decimal point.
void testJsonNumbers() {
	const char* samples[] = {"0", "-0", "0.45", "14.5", "-0.45", "1e-7", "2.5E+3", "0.1", "0.3",
	                         "123456789012345678901234567890", "3.141592653589793238462643",
	                         "1.7976931348623157e308", "4.9e-324", "9007199254740993", "1e22", "1e23",
	                         "0.000001234", "6.02214076e23", "1.0000000000000002"};
	for (const char* s : samples) {
		json::Value v;
		CHECK(json::parse(s, v));
		CHECK(v.asNumber() == std::strtod(s, nullptr));
		json::Value back;
		CHECK(json::parse(json::formatNumber(v.asNumber()), back) && back.asNumber() == v.asNumber());
	}
	CHECK(json::formatNumber(1e-7) == "1e-07");
	CHECK(json::formatNumber(-3) == "-3");

	// A locale with ',' as the decimal point must change nothing.
	const char* commaLocales[] = {"de_DE.UTF-8", "pt_BR.UTF-8", "fr_FR.UTF-8"};
	for (const char* loc : commaLocales) {
		if (!std::setlocale(LC_NUMERIC, loc)) continue;
		json::Value v;
		CHECK(json::parse("[0.45, 1.7976931348623157e308, 3.141592653589793238462643]", v));
		CHECK(v[0].asNumber() == 0.45);
		CHECK(json::formatNumber(0.45) == "0.45");
		CHECK(json::formatNumber(v[2].asNumber()) == "3.141592653589793");
		std::setlocale(LC_NUMERIC, "C");
	}
}

void testPattern() {
	using arena::schema::Pattern;
	auto matches = [](const char* pattern, const char* subject) {
		Pattern p;
		std::string err;
		if (!p.compile(pattern, &err)) {
			std::printf("    compile failed for %s: %s\n", pattern, err.c_str());
			return false;
		}
		return p.search(subject);
	};
	// The patterns the schemas use.
	CHECK(matches("^[a-z0-9_]+$", "pista_maluca"));
	CHECK(!matches("^[a-z0-9_]+$", "Pista"));
	CHECK(!matches("^[a-z0-9_]+$", ""));
	CHECK(matches("^[a-z0-9_]+@[0-9]+$", "ringue@1"));
	CHECK(!matches("^[a-z0-9_]+@[0-9]+$", "ringue@"));
	CHECK(matches("^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", "#ff00AA"));
	CHECK(matches("^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", "#ff00AA80"));
	CHECK(!matches("^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$", "#ff00AA8"));
	// Search semantics, quantifiers, classes, groups.
	CHECK(matches("b+", "aabbb"));
	CHECK(!matches("^b+", "aabbb"));
	CHECK(matches("^a(bc)*d$", "ad") && matches("^a(bc)*d$", "abcbcd") && !matches("^a(bc)*d$", "abd"));
	CHECK(matches("^x{2,3}$", "xxx") && !matches("^x{2,3}$", "xxxx") && matches("^x{2,}$", "xxxxx"));
	CHECK(matches("^colou?r$", "color") && matches("^colou?r$", "colour"));
	CHECK(matches("^[^0-9]+$", "abc") && !matches("^[^0-9]+$", "a1"));
	CHECK(matches("^\\d+\\.\\d+$", "14.5") && !matches("^\\d+\\.\\d+$", "14x5"));
	CHECK(matches("^\\w+\\s\\w+$", "ola mundo"));
	CHECK(matches("^(?:cat|dog)s?$", "dogs") && !matches("^(?:cat|dog)s?$", "cow"));
	CHECK(matches("^(a|ab)c$", "abc")); // backtracks into the group
	CHECK(matches("^[a-c-]+$", "a-b") && matches("^[]a]+$", "]a"));
	CHECK(matches("^.*$", "") && !matches("^.$", "\n"));
	CHECK(matches("^(a*)*$", "aaaa")); // empty iterations must not loop forever
	// Syntax it does not support is rejected at compile time, never silently misread.
	const char* unsupported[] = {"a*?", "a++", "\\bword", "(a)\\1", "\\D", "*a", "(ab", "ab)", "[ab", "a{2", "[z-a]", "^*"};
	for (const char* u : unsupported) {
		Pattern p;
		CHECK(!p.compile(u));
	}
}

// ------------------------------------------------------------------ schemas
void testEmbeddedSchemasUpToDate() {
	// The library validates with the schemas compiled into it (src/schemas_embedded.inc). They
	// must match the files; run tools/embed_schemas.py after editing a schema.
	Library lib;
	int files = 0;
	for (const auto& entry : std::filesystem::directory_iterator(ARENA_SCHEMA_DIR)) {
		const std::string name = entry.path().filename().string();
		if (name.size() < 12 || name.substr(name.size() - 12) != ".schema.json") continue;
		++files;
		std::string text;
		CHECK(readTextFile(entry.path().string(), text));
		const json::Value* embedded = lib.schemas().get(name);
		CHECK(embedded != nullptr);
		if (!embedded) {
			std::printf("    %s is not embedded: run python3 sim-core/tools/embed_schemas.py\n", name.c_str());
			continue;
		}
		const bool same = *embedded == parsed(text);
		if (!same) std::printf("    %s changed: run python3 sim-core/tools/embed_schemas.py\n", name.c_str());
		CHECK(same);
	}
	CHECK(files == 6);
}

void testSchemaValidator() {
	schema::Registry reg;
	std::string error;
	CHECK(!reg.add("bad.schema.json", R"({"type": "object", "propertys": {}})", &error));
	CHECK(error.find("propertys") != std::string::npos);
	CHECK(reg.add("t.schema.json", R"({
		"type": "object", "additionalProperties": false, "required": ["n"],
		"properties": {
			"n": {"type": "integer", "minimum": 1, "maximum": 3},
			"s": {"type": "string", "pattern": "^[a-z]+$", "maxLength": 3},
			"k": {"enum": ["a", "b"]},
			"l": {"type": "array", "uniqueItems": true, "items": {"$ref": "#/$defs/u"}}
		},
		"$defs": {"u": {"type": "number", "minimum": 0, "maximum": 1}}
	})", &error));
	CHECK(reg.validate("t.schema.json", parsed(R"({"n": 2, "s": "abc", "k": "a", "l": [0, 1]})")).empty());
	auto errors = reg.validate("t.schema.json", parsed(R"({"s": "ABCD", "k": "c", "l": [2, 2], "x": 1})"));
	CHECK(hasError(errors, "missing required property \"n\""));
	CHECK(hasError(errors, "/s: must match"));
	CHECK(hasError(errors, "/s: must have at most 3"));
	CHECK(hasError(errors, "/k: must be one of"));
	CHECK(hasError(errors, "/l/0: must be <= 1"));
	CHECK(hasError(errors, "/l: items 0 and 1 are repeated"));
	CHECK(hasError(errors, "/x: unknown property"));
	CHECK(hasError(reg.validate("t.schema.json", parsed(R"({"n": 1.5})")), "/n: must be integer"));
}

// ------------------------------------------------------------------ library
const char* kCompetitor = R"({
	"schemaVersion": 1, "type": "competitor", "id": "zequina", "version": 1, "authorId": "test",
	"name": "Zé Quina",
	"look": {"shape": "triangle", "color": "#123456"},
	"body": {"size": 0.5, "bounce": 0.4},
	"stats": {"speed": 3.5},
	"personality": {"aggression": 0.9, "caution": 0.1, "reaction": 0.2, "chaos": 0.3},
	"character": {"archetype": "bully", "traits": {"ego": 0.9, "grudge": 0.7, "pettiness": 0.4},
	              "quirks": ["spins_when_winning"], "voice": {"timbre": "deep", "pitch": -0.3, "speed": 1.2, "style": "loud", "catchphrases": ["Sai da frente!"]},
	              "evolution": {"maxDrift": 0.15, "locked": ["aggression"]}}
})";

void testBuiltinContentLoads() {
	Library& lib = builtin();
	auto errors = lib.check();
	for (const auto& e : errors) std::printf("    check: %s\n", e.c_str());
	CHECK(errors.empty());
	CHECK(lib.list(Kind::Competitor).size() == 8);
	CHECK(lib.list(Kind::Arena).size() == 4);
	CHECK(lib.list(Kind::GameMode).size() == 3);
	CHECK(lib.list(Kind::VideoPreset).size() == 2);
	CHECK(lib.list(Kind::Match).size() == 3);
	const Item* red = lib.find(Kind::Competitor, "red@1");
	CHECK(red && red->name == "Red");
	CHECK(lib.find(Kind::Competitor, "red") == red); // latest
	CHECK(lib.find(Kind::Competitor, "red@2") == nullptr);
	CHECK(lib.find(Kind::Arena, "red@1") == nullptr); // kinds are separate namespaces
}

void testVersions() {
	Library lib;
	AddResult r = lib.add(kCompetitor, "zequina.json");
	for (const auto& e : r.errors) std::printf("    %s\n", e.c_str());
	CHECK(r.ok && r.ref == "zequina@1");
	CHECK(lib.add(kCompetitor).ok); // identical re-add is fine

	json::Value v2 = parsed(kCompetitor);
	v2.set("name", json::Value("Zé Quina II"));
	AddResult clash = lib.addDocument(v2);
	CHECK(!clash.ok);
	CHECK(hasError(clash.errors, "already exists with different content"));

	v2.set("version", json::Value(2));
	CHECK(lib.addDocument(v2).ok);
	CHECK(lib.find(Kind::Competitor, "zequina")->version == 2);
	CHECK(lib.find(Kind::Competitor, "zequina@1")->name == "Zé Quina");
	CHECK(lib.list(Kind::Competitor).size() == 1);
	CHECK(lib.list(Kind::Competitor, true).size() == 2);

	json::Value future = parsed(kCompetitor);
	future.set("schemaVersion", json::Value(kSchemaVersion + 1));
	CHECK(hasError(lib.addDocument(future).errors, "newer app"));

	Ref ref;
	CHECK(parseRef("pista_maluca@12", ref) && ref.id == "pista_maluca" && ref.version == 12);
	CHECK(parseRef("red", ref) && ref.version == 0);
	CHECK(!parseRef("Red@1", ref));
	CHECK(!parseRef("red@01", ref));
	CHECK(!parseRef("red@", ref));
}

void testValidationMessages() {
	Library lib;
	json::Value c = parsed(kCompetitor);
	c.set("look", parsed(R"({"shape": "image", "color": "blue"})"));
	auto errors = lib.validate(c);
	CHECK(hasError(errors, "/look/color: must match"));
	CHECK(hasError(errors, "/look: missing required property \"image\""));

	json::Value arena = parsed(R"({
		"schemaVersion": 1, "type": "arena", "id": "x", "version": 1, "name": "X",
		"size": {"width": 9, "height": 16}, "supportedModes": [],
		"pieces": [{"kind": "finish", "y": 3}, {"kind": "finish", "y": 4}, {"kind": "bumper", "x": 20, "y": 3, "radius": 0.4},
		           {"kind": "spinner", "x": 1, "y": 1, "w": 1, "h": 0.2}, {"kind": "portal"}]
	})");
	errors = lib.validate(arena);
	CHECK(hasError(errors, "/pieces/3: missing required property \"spin\""));
	CHECK(hasError(errors, "/pieces/4/kind: must be one of"));
	arena.set("pieces", parsed(R"([{"kind": "finish", "y": 3}, {"kind": "finish", "y": 4}, {"kind": "bumper", "x": 20, "y": 3, "radius": 0.4}])"));
	errors = lib.validate(arena);
	CHECK(hasError(errors, "only one finish per arena"));
	CHECK(hasError(errors, "/pieces/2/x: outside the arena"));

	json::Value mode = parsed(R"({
		"schemaVersion": 1, "type": "gameMode", "id": "m", "version": 1, "name": "M",
		"template": "race", "requires": ["finish"], "params": {"greenMin": 5, "greenMax": 2, "maxSeconds": 200},
		"exposed": [{"param": "maxSeconds", "label": "T", "min": 30, "max": 90}]
	})");
	errors = lib.validate(mode);
	CHECK(hasError(errors, "template race needs \"spawn\""));
	CHECK(hasError(errors, "greenMin must be <= greenMax"));
	CHECK(hasError(errors, "outside min..max"));

	CHECK(hasError(lib.validate(parsed(R"({"schemaVersion": 1, "type": "song"})")), "/type"));
}

void testArenaModeCompatibility() {
	Library& lib = builtin();
	const Item* race = lib.find(Kind::GameMode, "race");
	const Item* last = lib.find(Kind::GameMode, "last_standing");
	const Item* ringue = lib.find(Kind::Arena, "ringue");
	const Item* pista = lib.find(Kind::Arena, "pista_maluca");
	const Item* mista = lib.find(Kind::Arena, "arena_mista");
	CHECK(race && last && ringue && pista && mista);
	if (!race || !last || !ringue || !pista || !mista) return;

	CHECK((lib.missingPieces(*ringue, *race) == std::vector<std::string>{"spawn", "finish"}));
	CHECK(lib.missingPieces(*pista, *race).empty());
	CHECK((lib.missingPieces(*pista, *last) == std::vector<std::string>{"platform"}));
	CHECK((lib.compatibleModes(*mista) == std::vector<std::string>{"last_standing", "race", "red_light"}));
	CHECK((lib.compatibleModes(*ringue) == std::vector<std::string>{"last_standing"}));

	std::vector<std::string> forRace;
	for (const Item* a : lib.arenasFor(*race)) forRace.push_back(a->id);
	CHECK((forRace == std::vector<std::string>{"arena_mista", "campo_aberto", "pista_maluca"}));

	// An arena that claims a mode it cannot host is caught by check().
	Library lib2;
	loadFolder(lib2, ARENA_CONTENT_DIR);
	json::Value liar = ringue->doc;
	liar.set("id", json::Value("ringue_mentiroso"));
	liar.set("supportedModes", parsed(R"(["last_standing", "race", "nope"])"));
	CHECK(lib2.addDocument(liar).ok);
	auto errors = lib2.check();
	CHECK(hasError(errors, "arena ringue_mentiroso@1 lists mode \"race\" but lacks: spawn, finish"));
	CHECK(hasError(errors, "lists mode \"nope\", which does not exist"));
}

void testResolveMatch() {
	Library& lib = builtin();
	json::Value m = lib.makeMatch("m1", "race", "pista_maluca", {"red", "blue", "green"}, 7);
	CHECK(m["mode"].asString() == "race@1");
	CHECK(m["competitors"][2].asString() == "green@1");
	ResolvedMatch r = lib.resolve(m);
	for (const auto& e : r.errors) std::printf("    %s\n", e.c_str());
	CHECK(r.ok());
	CHECK(r.config.competitors.size() == 3);
	CHECK(r.config.competitors[0].color == 0xe5484dffu);
	CHECK(r.config.arena.obstacles.size() == 6);
	CHECK(r.config.arena.finish.present && r.config.arena.finish.y == 1.5f);
	CHECK(r.config.mode.maxSeconds == 60.0f);

	// Player overrides: only exposed parameters, within their limits.
	m.set("params", parsed(R"({"maxSeconds": 45})"));
	CHECK(lib.resolve(m).config.mode.maxSeconds == 45.0f);
	m.set("params", parsed(R"({"maxSeconds": 500})"));
	CHECK(hasError(lib.resolve(m).errors, "/params/maxSeconds: must be between 30 and 90"));
	m.set("params", parsed(R"({"redGrace": 1})"));
	CHECK(hasError(lib.resolve(m).errors, "does not let players change it"));
	m.erase("params");

	json::Value wrong = m;
	wrong.set("arena", json::Value("ringue@1"));
	CHECK(hasError(lib.resolve(wrong).errors, "does not list mode \"race\""));
	wrong = m;
	wrong.set("competitors", parsed(R"(["red@1", "ghost@3"])"));
	CHECK(hasError(lib.resolve(wrong).errors, "competitor ghost@3 not found"));
	wrong = m;
	wrong.set("engineVersion", json::Value(static_cast<int>(kEngineVersion) + 1));
	CHECK(hasError(lib.resolve(wrong).errors, "/engineVersion"));

	// Last standing: the mode's bounce override and the platform piece reach the config.
	ResolvedMatch ls = lib.resolve(lib.makeMatch("m2", "last_standing", "ringue", {"red", "blue"}, 1));
	CHECK(ls.ok());
	CHECK(ls.config.competitors[0].bounce == 0.6f);
	CHECK(ls.config.arena.platform.present && ls.config.arena.platform.radius == 4.0f);
	CHECK(!ls.config.arena.walls);

	// Character hooks are carried, sorted, and do not affect the simulation.
	Library lib2;
	loadFolder(lib2, ARENA_CONTENT_DIR);
	CHECK(lib2.add(kCompetitor).ok);
	json::Value withChar = lib2.makeMatch("m3", "race", "campo_aberto", {"zequina", "red"}, 3);
	ResolvedMatch rc = lib2.resolve(withChar);
	CHECK(rc.ok());
	CHECK(rc.config.competitors[0].character.archetype == "bully");
	CHECK(rc.config.competitors[0].character.traits.size() == 3);
	CHECK(rc.config.competitors[0].character.traits[0].first == "ego");
	MatchConfig plain = rc.config;
	plain.competitors[0].character = Character{};
	Simulation a(rc.config), b(plain);
	a.run(kMaxTicks);
	b.run(kMaxTicks);
	CHECK(a.stateHash() == b.stateHash());
}

void testTeams() {
	Library& lib = builtin();
	json::Value m = lib.makeMatch("t", "last_standing", "ringue", {"red", "blue", "green", "pink"}, 5);
	m.set("teams", parsed("[0, 0, 1, 1]"));
	ResolvedMatch r = lib.resolve(m);
	CHECK(r.ok());
	CHECK(r.config.competitors[1].team == 0 && r.config.competitors[3].team == 1);
	Simulation sim(r.config);
	sim.run(kMaxTicks);
	CHECK(sim.done());
	m.set("teams", parsed("[0, 1]"));
	CHECK(hasError(lib.resolve(m).errors, "/teams"));
}

// The JSON content reproduces the matches the app used to build in GDScript: same competitors,
// arenas, modes and seed give the same hashes (see app/tests/smoke_test.gd).
void testContentMatchesPlay() {
	Library& lib = builtin();
	for (const Item* match : lib.list(Kind::Match)) {
		ResolvedMatch r = lib.resolve(match->doc);
		CHECK(r.ok());
		if (!r.ok()) continue;
		Simulation a(r.config), b(r.config);
		a.run(kMaxTicks);
		b.run(kMaxTicks);
		CHECK(a.done());
		CHECK(a.winner() >= 0);
		CHECK(a.stateHash() == b.stateHash());
	}
}

} // namespace

std::vector<std::string> contentGoldenLines() {
	std::vector<std::string> out;
	Library& lib = builtin();
	for (const Item* match : lib.list(Kind::Match)) {
		ResolvedMatch r = lib.resolve(match->doc);
		if (!r.ok()) {
			out.push_back("content:" + match->id + " (does not resolve)");
			continue;
		}
		Simulation sim(r.config);
		sim.run(kMaxTicks);
		char buf[160];
		std::snprintf(buf, sizeof(buf), "content:%s %u %d %016llx", match->id.c_str(), sim.tick(), sim.winner(),
		              static_cast<unsigned long long>(sim.stateHash()));
		out.push_back(buf);
	}
	return out;
}

std::vector<std::pair<const char*, std::function<void()>>> contentTestList() {
	return {
		{"json parse and dump", testJson},
		{"json numbers are locale-free", testJsonNumbers},
		{"schema pattern matcher", testPattern},
		{"embedded schemas are up to date", testEmbeddedSchemasUpToDate},
		{"schema validator", testSchemaValidator},
		{"built-in content loads and is consistent", testBuiltinContentLoads},
		{"content versions are immutable", testVersions},
		{"validation messages point at the field", testValidationMessages},
		{"arenas and modes: required pieces", testArenaModeCompatibility},
		{"match resolves into a config", testResolveMatch},
		{"teams", testTeams},
		{"content matches play deterministically", testContentMatchesPlay},
	};
}
