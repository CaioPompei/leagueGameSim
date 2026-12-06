#include "arena_sim.h"

#include "content_library.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <algorithm>
#include <cstdio>

using namespace godot;

namespace {

float num(const Dictionary& d, const char* key, float def) {
	if (!d.has(key)) return def;
	Variant v = d[key];
	if (v.get_type() == Variant::FLOAT || v.get_type() == Variant::INT) return static_cast<float>(static_cast<double>(v));
	return def;
}

bool flag(const Dictionary& d, const char* key, bool def) {
	if (!d.has(key)) return def;
	Variant v = d[key];
	return v.get_type() == Variant::BOOL ? static_cast<bool>(v) : def;
}

String str(const Dictionary& d, const char* key, const String& def) {
	if (!d.has(key)) return def;
	Variant v = d[key];
	return v.get_type() == Variant::STRING || v.get_type() == Variant::STRING_NAME ? String(v) : def;
}

Dictionary sub(const Dictionary& d, const char* key) {
	if (!d.has(key)) return Dictionary();
	Variant v = d[key];
	return v.get_type() == Variant::DICTIONARY ? Dictionary(v) : Dictionary();
}

std::string to_std(const String& s) { return std::string(s.utf8().get_data()); }

arena::MatchConfig parse_config(const Dictionary& c) {
	arena::MatchConfig cfg;
	if (c.has("seed")) cfg.seed = static_cast<uint64_t>(static_cast<int64_t>(c["seed"]));

	Dictionary a = sub(c, "arena");
	cfg.arena.width = num(a, "width", cfg.arena.width);
	cfg.arena.height = num(a, "height", cfg.arena.height);
	cfg.arena.view = str(a, "view", "top") == "side" ? arena::ViewKind::Side : arena::ViewKind::TopDown;
	cfg.arena.gravity = num(a, "gravity", cfg.arena.gravity);
	cfg.arena.walls = flag(a, "walls", cfg.arena.walls);
	if (a.has("obstacles")) {
		Array obs = a["obstacles"];
		for (int64_t i = 0; i < obs.size(); ++i) {
			Dictionary o = obs[i];
			arena::ObstacleDef d;
			String kind = str(o, "kind", "wall");
			d.kind = kind == "bumper" ? arena::ObstacleKind::Bumper
			         : kind == "spinner" ? arena::ObstacleKind::Spinner
			                             : arena::ObstacleKind::Wall;
			d.x = num(o, "x", 0.0f);
			d.y = num(o, "y", 0.0f);
			d.w = num(o, "w", d.w);
			d.h = num(o, "h", d.h);
			d.radius = num(o, "radius", d.radius);
			d.angle = num(o, "angle", 0.0f);
			d.spin = num(o, "spin", 0.0f);
			d.bounce = num(o, "bounce", d.bounce);
			d.strength = num(o, "strength", d.strength);
			cfg.arena.obstacles.push_back(d);
		}
	}

	// Arena pieces. Older configs carried them in "mode" (start_y, finish_y, platform_radius).
	Dictionary m = sub(c, "mode");
	Dictionary finish = sub(a, "finish"), spawn = sub(a, "spawn"), platform = sub(a, "platform");
	cfg.arena.finish.present = !finish.is_empty() || m.has("finish_y");
	cfg.arena.finish.y = num(finish, "y", num(m, "finish_y", cfg.arena.finish.y));
	cfg.arena.spawn.present = !spawn.is_empty() || m.has("start_y");
	cfg.arena.spawn.y = num(spawn, "y", num(m, "start_y", cfg.arena.spawn.y));
	cfg.arena.spawn.margin = num(spawn, "margin", cfg.arena.spawn.margin);
	cfg.arena.platform.present = !platform.is_empty() || m.has("platform_radius");
	cfg.arena.platform.x = num(platform, "x", cfg.arena.width * 0.5f);
	cfg.arena.platform.y = num(platform, "y", cfg.arena.height * 0.5f);
	cfg.arena.platform.radius = num(platform, "radius", num(m, "platform_radius", cfg.arena.platform.radius));

	String kind = str(m, "kind", "race");
	cfg.mode.kind = kind == "last_standing" ? arena::ModeKind::LastStanding
	                : kind == "red_light"   ? arena::ModeKind::RedLightGreenLight
	                                        : arena::ModeKind::Race;
	cfg.mode.aiEnabled = flag(m, "ai", cfg.mode.aiEnabled);
	cfg.mode.countdownSeconds = num(m, "countdown", cfg.mode.countdownSeconds);
	cfg.mode.maxSeconds = num(m, "max_seconds", cfg.mode.maxSeconds);
	cfg.mode.celebrationSeconds = num(m, "celebration", cfg.mode.celebrationSeconds);
	cfg.mode.settleSeconds = num(m, "settle", cfg.mode.settleSeconds);
	cfg.mode.greenMin = num(m, "green_min", cfg.mode.greenMin);
	cfg.mode.greenMax = num(m, "green_max", cfg.mode.greenMax);
	cfg.mode.redMin = num(m, "red_min", cfg.mode.redMin);
	cfg.mode.redMax = num(m, "red_max", cfg.mode.redMax);
	cfg.mode.moveTolerance = num(m, "move_tolerance", cfg.mode.moveTolerance);
	cfg.mode.redGrace = num(m, "red_grace", cfg.mode.redGrace);
	cfg.mode.minPlatformRadius = num(m, "min_platform_radius", cfg.mode.minPlatformRadius);
	cfg.mode.shrinkStartSeconds = num(m, "shrink_start", cfg.mode.shrinkStartSeconds);

	if (c.has("competitors")) {
		Array comps = c["competitors"];
		for (int64_t i = 0; i < comps.size(); ++i) {
			Dictionary d = comps[i];
			arena::CompetitorDef def;
			def.id = to_std(str(d, "id", String::num_int64(i)));
			def.name = to_std(str(d, "name", "?"));
			String shape = str(d, "shape", "circle");
			def.shape = shape == "box" ? arena::ShapeKind::Box
			            : shape == "triangle" ? arena::ShapeKind::Triangle
			                                  : arena::ShapeKind::Circle;
			def.size = num(d, "size", def.size);
			def.density = num(d, "density", def.density);
			def.bounce = num(d, "bounce", def.bounce);
			def.friction = num(d, "friction", def.friction);
			def.speed = num(d, "speed", def.speed);
			def.accel = num(d, "accel", def.accel);
			def.team = static_cast<int>(num(d, "team", -1.0f));
			Dictionary p = sub(d, "personality");
			def.personality.aggression = num(p, "aggression", def.personality.aggression);
			def.personality.caution = num(p, "caution", def.personality.caution);
			def.personality.reaction = num(p, "reaction", def.personality.reaction);
			def.personality.chaos = num(p, "chaos", def.personality.chaos);
			def.personality.greed = num(p, "greed", def.personality.greed);
			// Who it is (engine v5 reads the archetype and the traits): {"character": {"archetype",
			// "traits": {...}}} as resolve_match() gives it, or a bare "archetype" for quick configs.
			Dictionary ch = sub(d, "character");
			def.character.archetype = to_std(str(ch, "archetype", str(d, "archetype", "")));
			Dictionary tr = sub(ch, "traits");
			Array keys = tr.keys();
			for (int64_t k = 0; k < keys.size(); ++k)
				def.character.traits.emplace_back(to_std(String(keys[k])), static_cast<float>(double(tr[keys[k]])));
			std::sort(def.character.traits.begin(), def.character.traits.end());
			cfg.competitors.push_back(def);
		}
	}
	return cfg;
}

} // namespace

bool ArenaSim::setup(const Dictionary& config) {
	arena::MatchConfig cfg = parse_config(config);
	if (cfg.competitors.size() < 2) {
		UtilityFunctions::push_error("ArenaSim.setup: at least 2 competitors are required");
		sim_.reset();
		return false;
	}
	sim_ = std::make_unique<arena::Simulation>(cfg);
	return true;
}

bool ArenaSim::setup_match(const Ref<ContentLibrary>& library, const Dictionary& match) {
	if (library.is_null()) {
		UtilityFunctions::push_error("ArenaSim.setup_match: no ContentLibrary");
		sim_.reset();
		return false;
	}
	arena::content::ResolvedMatch r = library->library().resolve(variant_to_json(match));
	if (!r.ok()) {
		for (const auto& e : r.errors) UtilityFunctions::push_error("ArenaSim.setup_match: ", String::utf8(e.c_str()));
		sim_.reset();
		return false;
	}
	sim_ = std::make_unique<arena::Simulation>(r.config);
	return true;
}

Dictionary ArenaSim::get_result() const {
	Dictionary d;
	if (!sim_) return d;
	d["ticks"] = static_cast<int64_t>(sim_->tick());
	d["winner"] = static_cast<int64_t>(sim_->winner());
	Array ranking;
	for (int i : sim_->ranking()) ranking.push_back(static_cast<int64_t>(i));
	d["ranking"] = ranking;
	d["stateHash"] = get_state_hash();
	d["excitement"] = static_cast<double>(sim_->excitement());
	return d;
}

void ArenaSim::step(int ticks) {
	if (!sim_) return;
	for (int i = 0; i < ticks && !sim_->done(); ++i) sim_->step();
}

bool ArenaSim::is_ready() const { return sim_ != nullptr; }
bool ArenaSim::is_done() const { return sim_ ? sim_->done() : true; }
int ArenaSim::get_tick() const { return sim_ ? static_cast<int>(sim_->tick()) : 0; }
int ArenaSim::get_phase() const { return sim_ ? static_cast<int>(sim_->phase()) : 0; }
double ArenaSim::get_phase_seconds_left() const { return sim_ ? sim_->phaseSecondsLeft() : 0.0; }
double ArenaSim::get_platform_radius() const { return sim_ ? sim_->platformRadius() : 0.0; }

PackedFloat32Array ArenaSim::get_competitor_states() const {
	PackedFloat32Array out;
	if (!sim_) return out;
	const auto& cs = sim_->competitors();
	out.resize(static_cast<int64_t>(cs.size()) * kCompetitorStride);
	int64_t k = 0;
	for (const auto& c : cs) {
		out.set(k++, c.x);
		out.set(k++, c.y);
		out.set(k++, c.angle);
		out.set(k++, c.vx);
		out.set(k++, c.vy);
		out.set(k++, static_cast<float>(c.status));
		out.set(k++, c.frozen ? 1.0f : 0.0f);
		out.set(k++, static_cast<float>(c.place));
		out.set(k++, static_cast<float>(c.face));
		out.set(k++, static_cast<float>(c.goal));
		out.set(k++, static_cast<float>(c.goalTarget));
	}
	return out;
}

PackedFloat32Array ArenaSim::get_obstacle_states() const {
	PackedFloat32Array out;
	if (!sim_) return out;
	const auto& os = sim_->obstacles();
	out.resize(static_cast<int64_t>(os.size()) * kObstacleStride);
	int64_t k = 0;
	for (const auto& o : os) {
		out.set(k++, o.x);
		out.set(k++, o.y);
		out.set(k++, o.angle);
	}
	return out;
}

int ArenaSim::get_event_count() const { return sim_ ? static_cast<int>(sim_->events().size()) : 0; }

Array ArenaSim::get_events_since(int cursor) const {
	Array out;
	if (!sim_) return out;
	const auto& evs = sim_->events();
	for (size_t i = cursor < 0 ? 0u : static_cast<size_t>(cursor); i < evs.size(); ++i) {
		const arena::Event& e = evs[i];
		Dictionary d;
		d["tick"] = static_cast<int64_t>(e.tick);
		d["type"] = static_cast<int64_t>(e.type);
		d["a"] = static_cast<int64_t>(e.a);
		d["b"] = static_cast<int64_t>(e.b);
		d["value"] = static_cast<double>(e.value);
		d["extra"] = static_cast<int64_t>(e.extra);
		out.push_back(d);
	}
	return out;
}

int ArenaSim::get_winner() const { return sim_ ? sim_->winner() : -1; }
int ArenaSim::get_leader() const { return sim_ ? sim_->leader() : -1; }

PackedInt32Array ArenaSim::get_ranking() const {
	PackedInt32Array out;
	if (!sim_) return out;
	for (int i : sim_->ranking()) out.push_back(i);
	return out;
}

String ArenaSim::get_state_hash() const {
	if (!sim_) return String();
	char buf[17];
	std::snprintf(buf, sizeof(buf), "%016llx", static_cast<unsigned long long>(sim_->stateHash()));
	return String(buf);
}

double ArenaSim::get_excitement() const { return sim_ ? sim_->excitement() : 0.0; }

Array ArenaSim::rank_seeds(const Dictionary& config, int64_t first_seed, int count) const {
	Array out;
	arena::MatchConfig cfg = parse_config(config);
	if (cfg.competitors.size() < 2 || count <= 0) return out;
	for (const arena::SeedScore& s : arena::rankSeeds(cfg, static_cast<uint64_t>(first_seed), count)) {
		Dictionary d;
		d["seed"] = static_cast<int64_t>(s.seed);
		d["excitement"] = static_cast<double>(s.excitement);
		d["winner"] = static_cast<int64_t>(s.winner);
		d["seconds"] = static_cast<double>(s.ticks) / arena::kTicksPerSecond;
		out.push_back(d);
	}
	return out;
}

int ArenaSim::get_engine_version() const { return static_cast<int>(arena::kEngineVersion); }

void ArenaSim::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "config"), &ArenaSim::setup);
	ClassDB::bind_method(D_METHOD("setup_match", "library", "match"), &ArenaSim::setup_match);
	ClassDB::bind_method(D_METHOD("get_result"), &ArenaSim::get_result);
	ClassDB::bind_method(D_METHOD("step", "ticks"), &ArenaSim::step, DEFVAL(1));
	ClassDB::bind_method(D_METHOD("is_ready"), &ArenaSim::is_ready);
	ClassDB::bind_method(D_METHOD("is_done"), &ArenaSim::is_done);
	ClassDB::bind_method(D_METHOD("get_tick"), &ArenaSim::get_tick);
	ClassDB::bind_method(D_METHOD("get_phase"), &ArenaSim::get_phase);
	ClassDB::bind_method(D_METHOD("get_phase_seconds_left"), &ArenaSim::get_phase_seconds_left);
	ClassDB::bind_method(D_METHOD("get_platform_radius"), &ArenaSim::get_platform_radius);
	ClassDB::bind_method(D_METHOD("get_competitor_states"), &ArenaSim::get_competitor_states);
	ClassDB::bind_method(D_METHOD("get_obstacle_states"), &ArenaSim::get_obstacle_states);
	ClassDB::bind_method(D_METHOD("get_event_count"), &ArenaSim::get_event_count);
	ClassDB::bind_method(D_METHOD("get_events_since", "cursor"), &ArenaSim::get_events_since);
	ClassDB::bind_method(D_METHOD("get_winner"), &ArenaSim::get_winner);
	ClassDB::bind_method(D_METHOD("get_leader"), &ArenaSim::get_leader);
	ClassDB::bind_method(D_METHOD("get_ranking"), &ArenaSim::get_ranking);
	ClassDB::bind_method(D_METHOD("get_state_hash"), &ArenaSim::get_state_hash);
	ClassDB::bind_method(D_METHOD("get_excitement"), &ArenaSim::get_excitement);
	ClassDB::bind_method(D_METHOD("rank_seeds", "config", "first_seed", "count"), &ArenaSim::rank_seeds);
	ClassDB::bind_method(D_METHOD("get_engine_version"), &ArenaSim::get_engine_version);
}
