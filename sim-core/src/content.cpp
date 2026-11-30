#include "arena/content.h"

#include <algorithm>
#include <cstdlib>
#include <set>

namespace arena::content {

namespace {

struct EmbeddedSchema {
	const char* name;
	const char* text;
};

// Each entry is {"file.schema.json", "chunk" "chunk"...}: adjacent literals concatenate.
const EmbeddedSchema kEmbeddedSchemas[] = {
#include "schemas_embedded.inc"
};

const char* const kKindNames[] = {"competitor", "arena", "gameMode", "match", "videoPreset"};
const char* const kSchemaFiles[] = {"competitor.schema.json", "arena.schema.json", "game-mode.schema.json",
                                    "match.schema.json", "video-preset.schema.json"};

int kindIndex(Kind k) { return static_cast<int>(k); }

std::string join(const std::vector<std::string>& v, const char* sep = ", ") {
	std::string out;
	for (const auto& s : v) out += (out.empty() ? "" : sep) + s;
	return out;
}

// Parameter name in JSON -> field of ModeParams.
float* paramField(ModeParams& m, const std::string& name) {
	if (name == "countdownSeconds") return &m.countdownSeconds;
	if (name == "maxSeconds") return &m.maxSeconds;
	if (name == "celebrationSeconds") return &m.celebrationSeconds;
	if (name == "settleSeconds") return &m.settleSeconds;
	if (name == "greenMin") return &m.greenMin;
	if (name == "greenMax") return &m.greenMax;
	if (name == "redMin") return &m.redMin;
	if (name == "redMax") return &m.redMax;
	if (name == "moveTolerance") return &m.moveTolerance;
	if (name == "redGrace") return &m.redGrace;
	if (name == "minPlatformRadius") return &m.minPlatformRadius;
	if (name == "shrinkStartSeconds") return &m.shrinkStartSeconds;
	return nullptr;
}

// ModeParams of a GameMode document, before any per-match override.
ModeParams modeParams(const json::Value& modeDoc) {
	ModeParams m;
	ModeKind kind = ModeKind::Race;
	templateFromName(modeDoc["template"].asString(""), kind);
	m.kind = kind;
	m.aiEnabled = modeDoc["ai"].asBool(true);
	for (const auto& p : modeDoc["params"].members())
		if (float* f = paramField(m, p.first)) *f = p.second.asFloat();
	return m;
}

const json::Value* exposedEntry(const json::Value& modeDoc, const std::string& param) {
	for (const auto& e : modeDoc["exposed"].items())
		if (e["param"].asString("") == param) return &e;
	return nullptr;
}

} // namespace

// ================================================================== small helpers
const char* kindName(Kind k) { return kKindNames[kindIndex(k)]; }

bool kindFromName(const std::string& name, Kind& out) {
	for (Kind k : kAllKinds) {
		if (name == kindName(k)) {
			out = k;
			return true;
		}
	}
	return false;
}

const char* schemaFileFor(Kind k) { return kSchemaFiles[kindIndex(k)]; }

std::string Ref::str() const { return version > 0 ? id + "@" + std::to_string(version) : id; }

bool parseRef(const std::string& text, Ref& out) {
	size_t at = text.find('@');
	std::string id = at == std::string::npos ? text : text.substr(0, at);
	if (id.empty() || id.size() > 64) return false;
	for (char c : id)
		if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')) return false;
	int version = 0;
	if (at != std::string::npos) {
		std::string v = text.substr(at + 1);
		if (v.empty() || v.size() > 9 || v[0] == '0') return false;
		for (char c : v)
			if (c < '0' || c > '9') return false;
		version = std::atoi(v.c_str());
	}
	out.id = id;
	out.version = version;
	return true;
}

std::vector<std::string> templateRequires(ModeKind kind) {
	switch (kind) {
	case ModeKind::Race:
	case ModeKind::RedLightGreenLight: return {"finish", "spawn"};
	case ModeKind::LastStanding: return {"platform"};
	}
	return {};
}

bool templateFromName(const std::string& name, ModeKind& out) {
	if (name == "race") out = ModeKind::Race;
	else if (name == "last_standing") out = ModeKind::LastStanding;
	else if (name == "red_light") out = ModeKind::RedLightGreenLight;
	else return false;
	return true;
}

const char* templateName(ModeKind kind) {
	switch (kind) {
	case ModeKind::Race: return "race";
	case ModeKind::LastStanding: return "last_standing";
	case ModeKind::RedLightGreenLight: return "red_light";
	}
	return "race";
}

std::vector<std::string> piecesOf(const json::Value& arenaDoc) {
	std::set<std::string> kinds;
	for (const auto& p : arenaDoc["pieces"].items()) kinds.insert(p["kind"].asString(""));
	kinds.erase("");
	return {kinds.begin(), kinds.end()};
}

bool parseColor(const std::string& text, uint32_t& rgba) {
	if ((text.size() != 7 && text.size() != 9) || text[0] != '#') return false;
	uint32_t v = 0;
	for (size_t i = 1; i < text.size(); ++i) {
		char c = text[i];
		v <<= 4;
		if (c >= '0' && c <= '9') v |= static_cast<uint32_t>(c - '0');
		else if (c >= 'a' && c <= 'f') v |= static_cast<uint32_t>(c - 'a' + 10);
		else if (c >= 'A' && c <= 'F') v |= static_cast<uint32_t>(c - 'A' + 10);
		else return false;
	}
	rgba = text.size() == 7 ? (v << 8) | 0xffu : v;
	return true;
}

bool migrate(json::Value& doc, std::string& error) {
	if (!doc.isObject()) {
		error = "a content document must be a JSON object";
		return false;
	}
	const json::Value& sv = doc["schemaVersion"];
	if (!sv.isInteger() || sv.asInt() < 1) {
		error = "/schemaVersion: must be an integer >= 1";
		return false;
	}
	int64_t version = sv.asInt();
	if (version > kSchemaVersion) {
		error = "/schemaVersion: " + std::to_string(version) + " was written by a newer app (this one reads up to " +
		        std::to_string(kSchemaVersion) + ")";
		return false;
	}
	// One step per format change, oldest first:
	//   if (version == 1) { ...rename or add fields...; version = 2; }
	doc.set("schemaVersion", json::Value(static_cast<int64_t>(version)));
	return true;
}

// ================================================================== Library
Library::Library() {
	for (const EmbeddedSchema& s : kEmbeddedSchemas) {
		std::string error;
		schemas_.add(s.name, s.text, &error); // schemas are tested at build time; error stays empty
	}
}

size_t Library::size() const {
	size_t n = 0;
	for (const auto& entry : items_) n += entry.second.size();
	return n;
}

std::vector<std::string> Library::validate(const json::Value& input) const {
	json::Value doc = input;
	std::string error;
	if (!migrate(doc, error)) return {error};
	Kind kind;
	if (!kindFromName(doc["type"].asString(""), kind))
		return {"/type: must be one of competitor, arena, gameMode, match, videoPreset"};
	std::vector<std::string> errors = schemas_.validate(schemaFileFor(kind), doc);
	if (!errors.empty()) return errors;
	return validateSemantics(kind, doc);
}

std::vector<std::string> Library::validateSemantics(Kind kind, const json::Value& doc) const {
	std::vector<std::string> errors;
	switch (kind) {
	case Kind::Arena: {
		const float W = doc["size"]["width"].asFloat(), H = doc["size"]["height"].asFloat();
		std::map<std::string, int> singletons;
		const auto& pieces = doc["pieces"].items();
		for (size_t i = 0; i < pieces.size(); ++i) {
			const json::Value& p = pieces[i];
			const std::string kind = p["kind"].asString("");
			const std::string at = "/pieces/" + std::to_string(i);
			if (kind == "spawn" || kind == "finish" || kind == "platform") {
				if (++singletons[kind] == 2) errors.push_back(at + ": only one " + kind + " per arena");
			}
			if (p.has("x") && (p["x"].asNumber() < 0.0 || p["x"].asNumber() > W))
				errors.push_back(at + "/x: outside the arena (0.." + json::formatNumber(W) + ")");
			if (p.has("y") && (p["y"].asNumber() < 0.0 || p["y"].asNumber() > H))
				errors.push_back(at + "/y: outside the arena (0.." + json::formatNumber(H) + ")");
		}
		const json::Value* spawn = nullptr;
		const json::Value* finish = nullptr;
		for (const auto& p : pieces) {
			if (p["kind"].asString("") == "spawn") spawn = &p;
			if (p["kind"].asString("") == "finish") finish = &p;
		}
		if (spawn && finish && (*spawn)["y"].asNumber() == (*finish)["y"].asNumber())
			errors.push_back("/pieces: the finish line cannot be on the spawn line");
		if (doc["view"].asString("top") == "side" && !doc.has("gravity"))
			errors.push_back("/gravity: a side view arena needs gravity");
		break;
	}
	case Kind::GameMode: {
		ModeKind tmpl = ModeKind::Race;
		templateFromName(doc["template"].asString(""), tmpl);
		std::set<std::string> req;
		for (const auto& r : doc["requires"].items()) req.insert(r.asString());
		for (const std::string& need : templateRequires(tmpl))
			if (!req.count(need))
				errors.push_back("/requires: template " + std::string(templateName(tmpl)) + " needs \"" + need + "\"");
		ModeParams m = modeParams(doc);
		if (m.greenMin > m.greenMax) errors.push_back("/params: greenMin must be <= greenMax");
		if (m.redMin > m.redMax) errors.push_back("/params: redMin must be <= redMax");
		std::set<std::string> seen;
		const auto& exposed = doc["exposed"].items();
		for (size_t i = 0; i < exposed.size(); ++i) {
			const json::Value& e = exposed[i];
			const std::string at = "/exposed/" + std::to_string(i);
			const std::string param = e["param"].asString("");
			if (!seen.insert(param).second) errors.push_back(at + ": \"" + param + "\" is exposed twice");
			double lo = e["min"].asNumber(), hi = e["max"].asNumber();
			if (lo > hi) errors.push_back(at + ": min must be <= max");
			ModeParams copy = m;
			float* f = paramField(copy, param);
			if (f && (*f < lo || *f > hi))
				errors.push_back(at + ": the mode's own value " + json::formatNumber(*f) + " is outside min..max");
		}
		break;
	}
	case Kind::Match: {
		if (doc.has("teams") && doc["teams"].size() != doc["competitors"].size())
			errors.push_back("/teams: needs one entry per competitor");
		if (doc.has("result")) {
			for (const auto& r : doc["result"]["ranking"].items())
				if (r.asInt() >= static_cast<int64_t>(doc["competitors"].size()))
					errors.push_back("/result/ranking: index out of range");
		}
		break;
	}
	case Kind::Competitor:
	case Kind::VideoPreset: break;
	}
	return errors;
}

AddResult Library::add(const std::string& jsonText, const std::string& source) {
	json::Value doc;
	json::ParseError pe;
	if (!json::parse(jsonText, doc, &pe)) {
		AddResult r;
		r.errors.push_back((source.empty() ? "" : source + ": ") + pe.str());
		return r;
	}
	return addDocument(std::move(doc), source);
}

AddResult Library::addDocument(json::Value doc, const std::string& source) {
	AddResult r;
	const std::string prefix = source.empty() ? "" : source + ": ";
	std::string error;
	if (!migrate(doc, error)) {
		r.errors.push_back(prefix + error);
		return r;
	}
	for (const std::string& e : validate(doc)) r.errors.push_back(prefix + e);
	if (!r.errors.empty()) return r;

	Kind kind;
	kindFromName(doc["type"].asString(), kind);
	Item item;
	item.kind = kind;
	item.id = doc["id"].asString();
	item.version = static_cast<int>(doc["version"].asInt());
	item.name = doc["name"].asString("");
	item.source = source;
	auto& versions = items_[{kindIndex(kind), item.id}];
	auto existing = versions.find(item.version);
	if (existing != versions.end()) {
		if (!(existing->second.doc == doc)) {
			r.errors.push_back(prefix + kindName(kind) + " " + item.ref() +
			                   " already exists with different content; save it as a new version");
			return r;
		}
		r.ok = true;
		r.ref = item.ref();
		return r;
	}
	item.doc = std::move(doc);
	r.ref = item.ref();
	versions.emplace(item.version, std::move(item));
	r.ok = true;
	return r;
}

const Item* Library::find(Kind kind, const std::string& refText) const {
	Ref ref;
	if (!parseRef(refText, ref)) return nullptr;
	auto it = items_.find({kindIndex(kind), ref.id});
	if (it == items_.end() || it->second.empty()) return nullptr;
	if (ref.version == 0) return &it->second.rbegin()->second;
	auto v = it->second.find(ref.version);
	return v == it->second.end() ? nullptr : &v->second;
}

std::vector<const Item*> Library::list(Kind kind, bool allVersions) const {
	std::vector<const Item*> out;
	for (const auto& entry : items_) {
		if (entry.first.first != kindIndex(kind) || entry.second.empty()) continue;
		if (allVersions)
			for (const auto& v : entry.second) out.push_back(&v.second);
		else
			out.push_back(&entry.second.rbegin()->second);
	}
	return out;
}

std::vector<std::string> Library::missingPieces(const Item& arena, const Item& mode) const {
	std::vector<std::string> have = piecesOf(arena.doc);
	std::vector<std::string> missing;
	for (const auto& r : mode.doc["requires"].items())
		if (!std::binary_search(have.begin(), have.end(), r.asString())) missing.push_back(r.asString());
	return missing;
}

std::vector<std::string> Library::compatibleModes(const Item& arena) const {
	std::vector<std::string> out;
	for (const Item* mode : list(Kind::GameMode))
		if (missingPieces(arena, *mode).empty()) out.push_back(mode->id);
	return out;
}

std::vector<const Item*> Library::arenasFor(const Item& mode) const {
	std::vector<const Item*> out;
	for (const Item* arena : list(Kind::Arena)) {
		bool listed = false;
		for (const auto& m : arena->doc["supportedModes"].items()) listed = listed || m.asString() == mode.id;
		if (listed && missingPieces(*arena, mode).empty()) out.push_back(arena);
	}
	return out;
}

std::vector<std::string> Library::check() const {
	std::vector<std::string> errors;
	for (const Item* arena : list(Kind::Arena, true)) {
		for (const auto& m : arena->doc["supportedModes"].items()) {
			const Item* mode = find(Kind::GameMode, m.asString());
			if (!mode) {
				errors.push_back("arena " + arena->ref() + " lists mode \"" + m.asString() + "\", which does not exist");
				continue;
			}
			std::vector<std::string> missing = missingPieces(*arena, *mode);
			if (!missing.empty())
				errors.push_back("arena " + arena->ref() + " lists mode \"" + mode->id + "\" but lacks: " + join(missing));
		}
	}
	for (const Item* match : list(Kind::Match, true)) {
		ResolvedMatch r = resolve(match->doc);
		for (const auto& e : r.errors) errors.push_back("match " + match->ref() + ": " + e);
	}
	return errors;
}

void Library::checkParams(const Item& mode, const json::Value& params, std::vector<std::string>& errors) const {
	for (const auto& p : params.members()) {
		const json::Value* e = exposedEntry(mode.doc, p.first);
		if (!e) {
			errors.push_back("/params/" + p.first + ": mode " + mode.ref() + " does not let players change it");
			continue;
		}
		double v = p.second.asNumber();
		if (v < (*e)["min"].asNumber() || v > (*e)["max"].asNumber())
			errors.push_back("/params/" + p.first + ": must be between " + json::formatNumber((*e)["min"].asNumber()) +
			                 " and " + json::formatNumber((*e)["max"].asNumber()));
	}
}

ResolvedMatch Library::resolve(const json::Value& input) const {
	ResolvedMatch r;
	r.errors = validate(input);
	if (!r.errors.empty()) return r;
	json::Value doc = input;
	std::string ignored;
	migrate(doc, ignored);
	if (doc["type"].asString() != "match") {
		r.errors.push_back("/type: must be \"match\"");
		return r;
	}

	const int64_t engine = doc["engineVersion"].asInt();
	if (engine != static_cast<int64_t>(kEngineVersion))
		r.errors.push_back("/engineVersion: recorded with engine " + std::to_string(engine) +
		                   "; this build is engine " + std::to_string(kEngineVersion) + " and would play it differently");

	r.mode = find(Kind::GameMode, doc["mode"].asString());
	if (!r.mode) r.errors.push_back("/mode: game mode " + doc["mode"].asString() + " not found");
	r.arena = find(Kind::Arena, doc["arena"].asString());
	if (!r.arena) r.errors.push_back("/arena: arena " + doc["arena"].asString() + " not found");
	if (doc.has("videoPreset")) {
		r.videoPreset = find(Kind::VideoPreset, doc["videoPreset"].asString());
		if (!r.videoPreset) r.errors.push_back("/videoPreset: video preset " + doc["videoPreset"].asString() + " not found");
	}
	const auto& refs = doc["competitors"].items();
	for (size_t i = 0; i < refs.size(); ++i) {
		const Item* c = find(Kind::Competitor, refs[i].asString());
		if (!c) r.errors.push_back("/competitors/" + std::to_string(i) + ": competitor " + refs[i].asString() + " not found");
		r.competitors.push_back(c);
	}
	if (r.mode && r.arena) {
		bool listed = false;
		for (const auto& m : r.arena->doc["supportedModes"].items()) listed = listed || m.asString() == r.mode->id;
		if (!listed) r.errors.push_back("/arena: arena " + r.arena->ref() + " does not list mode \"" + r.mode->id + "\"");
		std::vector<std::string> missing = missingPieces(*r.arena, *r.mode);
		if (!missing.empty())
			r.errors.push_back("/arena: arena " + r.arena->ref() + " lacks what mode \"" + r.mode->id +
			                   "\" needs: " + join(missing));
	}
	if (r.mode) checkParams(*r.mode, doc["params"], r.errors);
	if (!r.errors.empty()) return r;

	MatchConfig& cfg = r.config;
	cfg.seed = static_cast<uint64_t>(doc["seed"].asInt());

	// Arena
	const json::Value& a = r.arena->doc;
	cfg.arena.width = a["size"]["width"].asFloat();
	cfg.arena.height = a["size"]["height"].asFloat();
	cfg.arena.view = a["view"].asString("top") == "side" ? ViewKind::Side : ViewKind::TopDown;
	cfg.arena.gravity = a["gravity"].asFloat(0.0f);
	cfg.arena.walls = a["walls"].asBool(true);
	cfg.arena.platform.x = cfg.arena.width * 0.5f;
	cfg.arena.platform.y = cfg.arena.height * 0.5f;
	for (const auto& p : a["pieces"].items()) {
		const std::string kind = p["kind"].asString();
		if (kind == "spawn") {
			cfg.arena.spawn.present = true;
			cfg.arena.spawn.y = p["y"].asFloat();
			cfg.arena.spawn.margin = p["margin"].asFloat(cfg.arena.spawn.margin);
		} else if (kind == "finish") {
			cfg.arena.finish.present = true;
			cfg.arena.finish.y = p["y"].asFloat();
		} else if (kind == "platform") {
			cfg.arena.platform.present = true;
			cfg.arena.platform.x = p["x"].asFloat();
			cfg.arena.platform.y = p["y"].asFloat();
			cfg.arena.platform.radius = p["radius"].asFloat();
		} else {
			ObstacleDef o;
			o.kind = kind == "bumper" ? ObstacleKind::Bumper : kind == "spinner" ? ObstacleKind::Spinner : ObstacleKind::Wall;
			o.x = p["x"].asFloat();
			o.y = p["y"].asFloat();
			o.w = p["w"].asFloat(o.w);
			o.h = p["h"].asFloat(o.h);
			o.radius = p["radius"].asFloat(o.radius);
			o.angle = p["angle"].asFloat(0.0f);
			o.spin = p["spin"].asFloat(0.0f);
			o.bounce = p["bounce"].asFloat(o.bounce);
			o.strength = p["strength"].asFloat(o.strength);
			cfg.arena.obstacles.push_back(o);
		}
	}

	// Mode, then the match's own overrides
	cfg.mode = modeParams(r.mode->doc);
	for (const auto& p : doc["params"].members())
		if (float* f = paramField(cfg.mode, p.first)) *f = p.second.asFloat();

	// Competitors
	const json::Value& overrides = r.mode->doc["competitorOverrides"];
	for (size_t i = 0; i < r.competitors.size(); ++i) {
		const Item& item = *r.competitors[i];
		const json::Value& c = item.doc;
		CompetitorDef d;
		d.id = item.id;
		d.name = item.name;
		const std::string shape = c["look"]["shape"].asString("circle");
		d.shape = shape == "box" ? ShapeKind::Box : shape == "triangle" ? ShapeKind::Triangle : ShapeKind::Circle;
		parseColor(c["look"]["color"].asString("#ff5555"), d.color);
		d.size = c["body"]["size"].asFloat(d.size);
		d.density = c["body"]["density"].asFloat(d.density);
		d.bounce = c["body"]["bounce"].asFloat(d.bounce);
		d.friction = c["body"]["friction"].asFloat(d.friction);
		if (overrides.has("bounce")) d.bounce = overrides["bounce"].asFloat();
		d.speed = c["stats"]["speed"].asFloat(d.speed);
		d.accel = c["stats"]["accel"].asFloat(d.accel);
		const json::Value& per = c["personality"];
		d.personality.aggression = per["aggression"].asFloat(d.personality.aggression);
		d.personality.caution = per["caution"].asFloat(d.personality.caution);
		d.personality.reaction = per["reaction"].asFloat(d.personality.reaction);
		d.personality.chaos = per["chaos"].asFloat(d.personality.chaos);
		d.personality.greed = per["greed"].asFloat(d.personality.greed);
		const json::Value& ch = c["character"];
		d.character.archetype = ch["archetype"].asString("");
		for (const auto& t : ch["traits"].members()) d.character.traits.emplace_back(t.first, t.second.asFloat());
		std::sort(d.character.traits.begin(), d.character.traits.end());
		if (doc.has("teams")) d.team = static_cast<int>(doc["teams"][i].asInt());
		cfg.competitors.push_back(d);
	}
	return r;
}

json::Value Library::makeMatch(const std::string& id, const std::string& modeRef, const std::string& arenaRef,
                               const std::vector<std::string>& competitorRefs, uint64_t seed,
                               std::vector<std::string>* errors) const {
	auto pin = [&](Kind kind, const std::string& ref) -> std::string {
		const Item* item = find(kind, ref);
		if (!item) {
			if (errors) errors->push_back(std::string(kindName(kind)) + " " + ref + " not found");
			return ref;
		}
		return item->ref();
	};
	json::Value doc = json::Value::object();
	doc.set("schemaVersion", json::Value(kSchemaVersion));
	doc.set("type", json::Value("match"));
	doc.set("id", json::Value(id));
	doc.set("version", json::Value(1));
	doc.set("engineVersion", json::Value(static_cast<int64_t>(kEngineVersion)));
	doc.set("seed", json::Value(static_cast<int64_t>(seed & 0x1FFFFFFFFFFFFFull)));
	doc.set("mode", json::Value(pin(Kind::GameMode, modeRef)));
	doc.set("arena", json::Value(pin(Kind::Arena, arenaRef)));
	json::Value comps = json::Value::array();
	for (const auto& c : competitorRefs) comps.push(json::Value(pin(Kind::Competitor, c)));
	doc.set("competitors", comps);
	return doc;
}

} // namespace arena::content
