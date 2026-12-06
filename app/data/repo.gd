extends Node
## Autoload "Repo": the only place screens get content from (competitors, modes, arenas, saved
## videos, settings). Built-in content comes from BuiltinContent; what the player creates is kept
## as JSON under user://rebulico/.
##
## This layer is meant to be swapped: when the engine's content API (GDExtension) lands, the
## bodies of these functions change and the screens don't. Keep the dictionaries below as the
## contract.
##
## Competitor: {id, version, name, shape, color, attrs{speed, weight, size, bounce, friction, accel},
##   personality{aggression, caution, greed, reaction, chaos}, archetype, uses, favorite, builtin, photo?}
##   every attr/trait is 0..1; for "reaction" 1 means fast.
## Mode: {id, name, kind, tagline, duration, icon, needs[], params[]}
## Arena: {id, version, name, floor, features[], modes[], arena{width, height, view, walls, obstacles[]},
##   lines{start_y, finish_y}, platform{x, y, radius}?, builtin}
## Video: {id, title, subtitle, season, episode, mode_id, arena_id, roster[], seed, params{},
##   seconds, status ("exported" | "draft"), path, created}

signal changed(kind: String)

const DIR := "user://rebulico/"
const PLAYER := "player"

## Every competitor and arena, shipped or made by the player, every version of it.
var lib: ContentLibrary
## Documents the player made (all versions), kept so the library can be rebuilt on the next start.
var _docs: Array = []
var _shipped: Dictionary = {}       # "competitor:id" / "arena:id" -> true
var _hidden: Array = []             # competitor ids taken off the cast (versions stay for old videos)
var _favorites: Array = []
var _uses: Dictionary = {}
var _photos: Dictionary = {}
var _videos: Array = []
var settings := {
	"language": "pt_BR", "music": 0.7, "sfx": 0.85, "vibrate": true,
	"quality": "1080p60", "captions": true, "keep_awake": true,
}
var stats := {"last_mode": "race", "last_arena": {}, "episode": 0, "season": 1, "onboarded": false}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	lib = ContentLibrary.new()
	lib.load_folder("res://content")
	lib.load_folder("res://data/content")
	for t in ["competitor", "arena"]:
		for item in lib.list(t, true):
			_shipped["%s:%s" % [t, item["id"]]] = true
	var d := _load("data.json")
	_hidden = d.get("hidden", [])
	_favorites = d.get("favorites", [])
	_uses = d.get("uses", {})
	_photos = d.get("photos", {})
	_videos = d.get("videos", [])
	settings.merge(d.get("settings", {}), true)
	stats.merge(d.get("stats", {}), true)
	for doc in d.get("docs", []):
		_register(doc)
	_migrate_v0(d)


func save() -> void:
	var f := FileAccess.open(DIR + "data.json", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"docs": _docs, "hidden": _hidden, "favorites": _favorites, "uses": _uses, "photos": _photos,
		"videos": _videos, "settings": settings, "stats": stats,
	}, "\t"))


func _load(name: String) -> Dictionary:
	if not FileAccess.file_exists(DIR + name):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DIR + name))
	return parsed if parsed is Dictionary else {}


## Adds a document to the library. Returns false (and logs why) if the engine refuses it.
func _register(doc: Dictionary) -> bool:
	var res: Dictionary = lib.add(doc, "player")
	var errors: Array = Array(res.get("errors", PackedStringArray()))
	if not errors.is_empty():
		push_warning("Repo: %s@%s refused: %s" % [doc.get("id"), doc.get("version"), ", ".join(errors)])
		return false
	_docs.append(doc)
	return true


## Data saved before content moved to the engine's documents (UI dictionaries keyed by id).
func _migrate_v0(d: Dictionary) -> void:
	if not d.has("competitors") and not d.has("arenas"):
		return
	for id in d.get("competitors", {}):
		var c: Dictionary = d["competitors"][id]
		_uses[id] = int(c.get("uses", 0))
		save_competitor(c, true)
	for id in d.get("arenas", {}):
		if not ContentBridge.LEGACY_ARENA.has(id):
			save_arena(d["arenas"][id], true)
	save()


func _latest(type: String, id: String) -> Dictionary:
	return lib.get_item(type, id) if id != "" and lib.has_item(type, id) else {}


func ref_of(type: String, id: String) -> String:
	var doc := _latest(type, id)
	return "" if doc.is_empty() else "%s@%d" % [doc["id"], int(doc["version"])]


# ------------------------------------------------------------------ competitors
func competitors() -> Array:
	var out := []
	for item in lib.list("competitor"):
		var doc: Dictionary = item["doc"]
		if not ContentBridge.is_cast(doc) or doc["id"] in _hidden:
			continue
		out.append(_ui_competitor(doc))
	out.sort_custom(func(a, b): return a["builtin"] and not b["builtin"])
	return out


func _ui_competitor(doc: Dictionary) -> Dictionary:
	var c := ContentBridge.doc_to_competitor(doc)
	var id: String = c["id"]
	c["builtin"] = _shipped.has("competitor:" + id)
	c["favorite"] = id in _favorites
	c["uses"] = int(_uses.get(id, 0))
	if _photos.has(id):
		c["photo"] = _photos[id]
	return c


func competitor(id: String) -> Dictionary:
	var doc := _latest("competitor", id)
	return {} if doc.is_empty() or not ContentBridge.is_cast(doc) else _ui_competitor(doc)


func new_competitor() -> Dictionary:
	var sw: Array = RB.SWATCHES[randi() % RB.SWATCHES.size()]
	return {
		"id": "", "name": random_name(), "shape": Avatar.SHAPES[randi() % Avatar.SHAPES.size()], "color": sw[0],
		"attrs": {"speed": 0.5, "weight": 0.5, "size": 0.5, "bounce": 0.5},
		"personality": {"aggression": 0.5, "caution": 0.5, "greed": 0.5, "reaction": 0.5, "chaos": 0.3},
		"uses": 0,
	}


## Saves the competitor as a new version when anything about it changed (old videos keep the
## version they were made with). Uses, favourite and photo live beside the document.
func save_competitor(c: Dictionary, quiet := false) -> String:
	var id := str(c.get("id", ""))
	if id == "":
		id = "c-%d-%d" % [Time.get_unix_time_from_system(), randi() % 10000]
	if c.has("uses"):
		_uses[id] = int(c["uses"])
	if str(c.get("photo", "")) != "":
		_photos[id] = c["photo"]
	var cc := c.duplicate(true)
	cc["id"] = id
	var prev := _latest("competitor", id)
	var version := 1 if prev.is_empty() else int(prev["version"]) + 1
	var doc := ContentBridge.competitor_to_doc(cc, version, PLAYER)
	if prev.is_empty() or not ContentBridge.same_content(doc, prev):
		_register(doc)
	_hidden.erase(id)
	if not quiet:
		save()
		changed.emit("competitors")
	return id


## Takes it off the cast right away and returns what undo_delete_competitor() needs.
func delete_competitor(id: String) -> Dictionary:
	var c := competitor(id)
	if not id in _hidden:
		_hidden.append(id)
	save()
	changed.emit("competitors")
	return {"competitor": c}


func undo_delete_competitor(token: Dictionary) -> void:
	var c: Dictionary = token.get("competitor", {})
	if c.is_empty():
		return
	_hidden.erase(c["id"])
	save()
	changed.emit("competitors")


func duplicate_competitor(id: String) -> String:
	var c := competitor(id)
	c["id"] = ""
	c["name"] = "%s 2" % c["name"]
	c["uses"] = 0
	return save_competitor(c)


func set_favorite(id: String, on: bool) -> void:
	if on and not id in _favorites:
		_favorites.append(id)
	elif not on:
		_favorites.erase(id)
	save()
	changed.emit("competitors")


const _NAME_A := ["Zé", "Dona", "Seu", "Tia", "Mestre", "Dr.", "Capitão", "Vovó"]
const _NAME_B := ["Bolota", "Pipoca", "Quindim", "Faísca", "Torresmo", "Biju", "Paçoca", "Cocada", "Tampinha", "Jujuba", "Brigadeiro", "Rapadura"]

func random_name() -> String:
	if randf() < 0.5:
		return _NAME_B[randi() % _NAME_B.size()]
	return "%s %s" % [_NAME_A[randi() % _NAME_A.size()], _NAME_B[randi() % _NAME_B.size()]]


# ------------------------------------------------------------------ modes
## The app's presets for each mode (names, the five tunable parameters) with what an arena needs
## taken from the engine's mode document.
func modes() -> Array:
	var out := []
	for m in BuiltinContent.MODES:
		out.append(mode(m["id"]))
	return out


func mode(id: String) -> Dictionary:
	var m: Dictionary = BuiltinContent.MODES[0]
	for mm in BuiltinContent.MODES:
		if mm["id"] == id:
			m = mm
	var out := m.duplicate(true)
	var doc := _latest("gameMode", out["id"])
	if not doc.is_empty():
		out["needs"] = ContentBridge.needs_of(doc)
		out["ref"] = "%s@%d" % [doc["id"], int(doc["version"])]
	return out
func mode_defaults(id: String) -> Dictionary:
	var out := {}
	for p in mode(id)["params"]:
		out[p["key"]] = p["default"]
	return out


## The rules card sentence. It goes into the video too, so it has to read well out loud.
func rules_sentence(mode_id: String, params: Dictionary) -> String:
	var p := mode_defaults(mode_id)
	p.merge(params, true)
	var podium := int(p["podium"])
	var who := "O primeiro" if podium == 1 else "Os %d primeiros" % podium
	var secs := int(p["max_seconds"])
	match mode(mode_id)["kind"]:
		"race":
			var obs: String = {"poucos": "poucos obstáculos", "normal": "obstáculos", "muitos": "muitos obstáculos"}[p["obstacles"]]
			var start := " Largada em fila." if p["start"] == "fila" else ""
			return "%s a cruzar a linha %s no pódio. Até %d s, com %s.%s" % [who, "sobe" if podium == 1 else "sobem", secs, obs, start]
		"last_standing":
			return "A plataforma começa a encolher aos %d s. Quem cai, sai. %s de pé %s no pódio." % [int(p["shrink_start"]), "O último" if podium == 1 else "Os %d últimos" % podium, "sobe" if podium == 1 else "sobem"]
		_:
			var fiscal: String = {"bonzinho": "O fiscal é bonzinho.", "normal": "", "rigoroso": "O fiscal é rigoroso."}[p["tolerance"]]
			return "Mexeu no vermelho, congela. %s a cruzar a linha %s no pódio. Até %d s. %s" % [who, "sobe" if podium == 1 else "sobem", secs, fiscal]


# ------------------------------------------------------------------ arenas
func arenas() -> Array:
	var out := []
	for item in lib.list("arena"):
		out.append(_ui_arena(item["doc"]))
	# Arenas made for one mode first, so each mode's default is a specialist, not the mixed one.
	out.sort_custom(func(a, b): return (a["modes"] as Array).size() < (b["modes"] as Array).size())
	return out


func _ui_arena(doc: Dictionary) -> Dictionary:
	var a := ContentBridge.doc_to_arena(doc)
	a["builtin"] = _shipped.has("arena:" + str(a["id"]))
	return a


func arena(id: String) -> Dictionary:
	id = ContentBridge.LEGACY_ARENA.get(id, id)
	var doc := _latest("arena", id)
	return {} if doc.is_empty() else _ui_arena(doc)


## {ok, missing[], reason}: whether an arena can host a mode, and if not, why in words.
## Missing pieces come first; a shipped arena also has to list the mode as one it was made for.
func arena_fit(a: Dictionary, mode_id: String) -> Dictionary:
	var missing := []
	var feats: Array = a.get("features", ContentBridge.features(a))
	for need in mode(mode_id)["needs"]:
		if not need in feats:
			missing.append(need)
	var reason := ""
	if not missing.is_empty():
		reason = "Não serve: " + BuiltinContent.NEED_REASON[missing[0]]
	elif a.get("builtin", false) and a.has("modes") and not mode_id in a["modes"]:
		return {"ok": false, "missing": [], "reason": "Não serve: não foi feita para esse modo"}
	return {"ok": missing.is_empty(), "missing": missing, "reason": reason}


## Modes this arena hosts, for the chips on its card.
func arena_modes(a: Dictionary) -> Array:
	var out := []
	for m in BuiltinContent.MODES:
		if arena_fit(a, m["id"])["ok"]:
			out.append(m["id"])
	return out


func arenas_for_mode(mode_id: String) -> Array:
	return arenas().filter(func(a): return arena_fit(a, mode_id)["ok"])


## Features follow from the pieces, so the editor never has to ask.
func arena_features(arena_def: Dictionary, lines: Dictionary) -> Array:
	return ContentBridge.features({"arena": arena_def, "lines": lines})


func new_arena() -> Dictionary:
	return {"id": "", "name": "Minha arena", "floor": "#BDF2D5", "features": ["finish", "open"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": []},
		"lines": {"start_y": 14.0, "finish_y": 2.0}}


## Saves as a new version when it changed; the player's arena hosts every mode its pieces allow.
func save_arena(a: Dictionary, quiet := false) -> String:
	var aa := a.duplicate(true)
	var id := str(aa.get("id", ""))
	if id == "" or _shipped.has("arena:" + id):
		id = "a-%d-%d" % [Time.get_unix_time_from_system(), randi() % 10000]
	aa["id"] = id
	aa.erase("builtin")
	aa.erase("modes")
	if aa["arena"].get("walls", true):
		aa.erase("platform")
	aa["features"] = arena_features(aa["arena"], aa.get("lines", {}))
	var hosts := []
	for m in BuiltinContent.MODES:
		if arena_fit(aa, m["id"])["ok"]:
			hosts.append(m["id"])
	var prev := _latest("arena", id)
	var version := 1 if prev.is_empty() else int(prev["version"]) + 1
	var doc := ContentBridge.arena_to_doc(aa, version, PLAYER, hosts)
	if prev.is_empty() or not ContentBridge.same_content(doc, prev):
		_register(doc)
	if not quiet:
		save()
		changed.emit("arenas")
	return id


# ------------------------------------------------------------------ videos
func videos() -> Array:
	return _videos.duplicate(true)


func add_video(v: Dictionary) -> Dictionary:
	var vv := v.duplicate(true)
	if str(vv.get("id", "")) == "":
		vv["id"] = "v-%d-%d" % [Time.get_unix_time_from_system(), randi() % 10000]
	vv["created"] = Time.get_unix_time_from_system()
	_videos.push_front(vv)
	save()
	changed.emit("videos")
	return vv


func delete_video(id: String) -> Dictionary:
	for i in _videos.size():
		if _videos[i]["id"] == id:
			var v: Dictionary = _videos[i]
			_videos.remove_at(i)
			save()
			changed.emit("videos")
			return {"video": v, "index": i}
	return {}


func undo_delete_video(token: Dictionary) -> void:
	if token.is_empty():
		return
	_videos.insert(mini(int(token["index"]), _videos.size()), token["video"])
	save()
	changed.emit("videos")


func set_setting(key: String, value) -> void:
	settings[key] = value
	save()


# ------------------------------------------------------------------ matches
## Turns a pick (roster, mode + params, arena, seed) into the config ArenaSim.setup() takes.
## The engine resolves a Match document (pinned versions, so it replays the same later); the
## app's mode presets (podium, obstacles, ring size, red light...) are applied on top.
func build_config(roster: Array, mode_id: String, params: Dictionary, arena_id: String, match_seed: int,
		title := "", subtitle := "") -> Dictionary:
	var m := mode(mode_id)
	var p := mode_defaults(mode_id)
	p.merge(params, true)
	var a := arena(arena_id)
	if a.is_empty() or not arena_fit(a, mode_id)["ok"]:
		var fits := arenas_for_mode(mode_id)
		a = fits[0] if not fits.is_empty() else arenas()[0]
	var refs := PackedStringArray()
	for id in roster:
		var r := ref_of("competitor", str(id))
		if r != "":
			refs.append(r)
	var match_doc: Dictionary = lib.make_match(m.get("ref", mode_id), "%s@%d" % [a["id"], a["version"]], refs, match_seed)
	var cfg: Dictionary = lib.resolve_match(match_doc)
	var errors: Array = Array(cfg.get("errors", PackedStringArray()))
	if not errors.is_empty():
		push_error("Repo.build_config: " + ", ".join(errors))
		return {}
	var mode_def: Dictionary = cfg["mode"]
	var arena_def: Dictionary = cfg["arena"]
	mode_def["max_seconds"] = float(p["max_seconds"])
	match m["kind"]:
		"race":
			var obs: Array = arena_def["obstacles"]
			if p["obstacles"] == "poucos":
				var kept := []
				for i in obs.size():
					if i % 2 == 0:
						kept.append(obs[i])
				arena_def["obstacles"] = kept
			elif p["obstacles"] == "muitos":
				arena_def["obstacles"] = obs + _extra_bumpers(arena_def, a.get("lines", {}))
		"last_standing":
			var scale: float = {"pequeno": 0.8, "medio": 1.0, "grande": 1.1}[p["platform"]]
			if arena_def.has("platform"):
				arena_def["platform"]["radius"] = float(arena_def["platform"]["radius"]) * scale
				mode_def["platform_radius"] = arena_def["platform"]["radius"]
			mode_def["shrink_start"] = float(p["shrink_start"])
		"red_light":
			var red: Array = {"curto": [1.0, 2.0], "normal": [1.5, 3.0], "longo": [2.5, 4.0]}[p["red_length"]]
			mode_def["red_min"] = red[0]
			mode_def["red_max"] = red[1]
			mode_def["move_tolerance"] = {"bonzinho": 0.55, "normal": 0.35, "rigoroso": 0.2}[p["tolerance"]]
	for c in cfg["competitors"]:
		var ui := competitor(str(c["id"]))
		c["look"] = ui.get("shape", ContentBridge.SIM_TO_UI_SHAPE.get(str(c.get("shape", "circle")), "circulo"))
		if bool(p.get("chaos_boost", false)):
			c["personality"]["chaos"] = clampf(float(c["personality"]["chaos"]) + 0.3, 0.0, 1.0)
	cfg["title"] = title if title != "" else m["name"]
	cfg["subtitle"] = subtitle if subtitle != "" else m["tagline"]
	cfg["mode_id"] = mode_id
	cfg["arena_id"] = a["id"]
	cfg["arena_name"] = a["name"]
	cfg["floor"] = a.get("floor", "#BDF2D5")
	cfg["podium"] = int(p["podium"])
	cfg["params"] = p
	return cfg


func _extra_bumpers(arena_def: Dictionary, lines: Dictionary) -> Array:
	var top: float = lines.get("finish_y", 2.0) + 1.5
	var bottom: float = lines.get("start_y", 14.0) - 2.0
	var out := []
	for i in 4:
		var y := lerpf(top, bottom, (i + 0.5) / 4.0)
		var x := 2.6 if i % 2 == 0 else 6.4
		out.append({"kind": "bumper", "x": x, "y": y, "radius": 0.4})
	return out


## Simulação: a ready-to-watch pick for a mode (roster of 6 and an arena that fits).
func suggest(mode_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var pool := competitors()
	pool.sort_custom(func(a, b): return int(a.get("uses", 0)) > int(b.get("uses", 0)))
	var picks := pool.slice(0, mini(9, pool.size()))
	for i in range(picks.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = picks[i]
		picks[i] = picks[j]
		picks[j] = t
	var roster := []
	for c in picks.slice(0, mini(6, picks.size())):
		roster.append(c["id"])
	var fits := arenas_for_mode(mode_id)
	var a: Dictionary = fits[rng.randi_range(0, fits.size() - 1)] if not fits.is_empty() else {}
	return {"roster": roster, "arena_id": a.get("id", "")}
