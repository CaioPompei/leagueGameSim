extends Node
## Autoload "Repo": the only place screens get content from (competitors, modes, arenas, saved
## videos, settings). Built-in content comes from BuiltinContent; what the player creates is kept
## as JSON under user://rebulico/.
##
## This layer is meant to be swapped: when the engine's content API (GDExtension) lands, the
## bodies of these functions change and the screens don't. Keep the dictionaries below as the
## contract.
##
## Competitor: {id, name, shape, color, attrs{speed, weight, size, bounce}, personality{aggression,
##   caution, greed, reaction, chaos}, uses, favorite, builtin}
##   every attr/trait is 0..1; for "reaction" 1 means fast.
## Mode: {id, name, kind, tagline, duration, icon, needs[], params[]}
## Arena: {id, name, floor, features[], arena{...sim ArenaDef...}, lines{start_y, finish_y}, builtin}
## Video: {id, title, subtitle, season, episode, mode_id, arena_id, roster[], seed, params{},
##   seconds, status ("exported" | "draft"), path, created}

signal changed(kind: String)

const DIR := "user://rebulico/"

var _user_competitors: Dictionary = {}
var _user_arenas: Dictionary = {}
var _hidden_builtin: Array = []
var _favorites: Array = []
var _videos: Array = []
var settings := {
	"language": "pt_BR", "music": 0.7, "sfx": 0.85, "vibrate": true,
	"quality": "1080p60", "captions": true, "keep_awake": true,
}
var stats := {"last_mode": "race", "last_arena": {}, "episode": 0, "season": 1, "onboarded": false}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var d := _load("data.json")
	_user_competitors = d.get("competitors", {})
	_user_arenas = d.get("arenas", {})
	_hidden_builtin = d.get("hidden", [])
	_favorites = d.get("favorites", [])
	_videos = d.get("videos", [])
	settings.merge(d.get("settings", {}), true)
	stats.merge(d.get("stats", {}), true)


func save() -> void:
	var f := FileAccess.open(DIR + "data.json", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"competitors": _user_competitors, "arenas": _user_arenas, "hidden": _hidden_builtin,
		"favorites": _favorites, "videos": _videos, "settings": settings, "stats": stats,
	}, "\t"))


func _load(name: String) -> Dictionary:
	if not FileAccess.file_exists(DIR + name):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(DIR + name))
	return parsed if parsed is Dictionary else {}


# ------------------------------------------------------------------ competitors
func competitors() -> Array:
	var out := []
	for c in BuiltinContent.COMPETITORS:
		if c["id"] in _hidden_builtin:
			continue
		var cc: Dictionary = _user_competitors.get(c["id"], c).duplicate(true)
		cc["builtin"] = true
		out.append(cc)
	for id in _user_competitors:
		if not _is_builtin_competitor(id):
			out.append(_user_competitors[id].duplicate(true))
	for c in out:
		c["favorite"] = c["id"] in _favorites
	return out


func competitor(id: String) -> Dictionary:
	for c in competitors():
		if c["id"] == id:
			return c
	return {}


func new_competitor() -> Dictionary:
	var sw: Array = RB.SWATCHES[randi() % RB.SWATCHES.size()]
	return {
		"id": "", "name": random_name(), "shape": Avatar.SHAPES[randi() % Avatar.SHAPES.size()], "color": sw[0],
		"attrs": {"speed": 0.5, "weight": 0.5, "size": 0.5, "bounce": 0.5},
		"personality": {"aggression": 0.5, "caution": 0.5, "greed": 0.5, "reaction": 0.5, "chaos": 0.3},
		"uses": 0,
	}


func save_competitor(c: Dictionary) -> String:
	var cc := c.duplicate(true)
	if str(cc.get("id", "")) == "":
		cc["id"] = "c-%d-%d" % [Time.get_unix_time_from_system(), randi() % 10000]
	for k in ["favorite", "builtin", "_adv_open", "photo_source"]:
		cc.erase(k)
	_user_competitors[cc["id"]] = cc
	save()
	changed.emit("competitors")
	return cc["id"]


## Deletes right away and returns what undo_delete_competitor() needs to bring it back.
func delete_competitor(id: String) -> Dictionary:
	var c := competitor(id)
	var token := {"competitor": c, "user": _user_competitors.get(id)}
	_user_competitors.erase(id)
	if _is_builtin_competitor(id) and not id in _hidden_builtin:
		_hidden_builtin.append(id)
	save()
	changed.emit("competitors")
	return token


func undo_delete_competitor(token: Dictionary) -> void:
	var c: Dictionary = token.get("competitor", {})
	if c.is_empty():
		return
	_hidden_builtin.erase(c["id"])
	if token.get("user") != null:
		_user_competitors[c["id"]] = token["user"]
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


func _is_builtin_competitor(id: String) -> bool:
	for c in BuiltinContent.COMPETITORS:
		if c["id"] == id:
			return true
	return false


const _NAME_A := ["Zé", "Dona", "Seu", "Tia", "Mestre", "Dr.", "Capitão", "Vovó"]
const _NAME_B := ["Bolota", "Pipoca", "Quindim", "Faísca", "Torresmo", "Biju", "Paçoca", "Cocada", "Tampinha", "Jujuba", "Brigadeiro", "Rapadura"]

func random_name() -> String:
	if randf() < 0.5:
		return _NAME_B[randi() % _NAME_B.size()]
	return "%s %s" % [_NAME_A[randi() % _NAME_A.size()], _NAME_B[randi() % _NAME_B.size()]]


# ------------------------------------------------------------------ modes
func modes() -> Array:
	return BuiltinContent.MODES.duplicate(true)


func mode(id: String) -> Dictionary:
	for m in BuiltinContent.MODES:
		if m["id"] == id:
			return m.duplicate(true)
	return BuiltinContent.MODES[0].duplicate(true)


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
	for a in BuiltinContent.ARENAS:
		var aa: Dictionary = _user_arenas.get(a["id"], a).duplicate(true)
		aa["builtin"] = true
		out.append(aa)
	for id in _user_arenas:
		if not _is_builtin_arena(id):
			out.append(_user_arenas[id].duplicate(true))
	return out


func arena(id: String) -> Dictionary:
	for a in arenas():
		if a["id"] == id:
			return a
	return {}


## {ok, missing[], reason}: whether an arena can host a mode, and if not, why in words.
func arena_fit(a: Dictionary, mode_id: String) -> Dictionary:
	var missing := []
	var feats: Array = a.get("features", [])
	for need in mode(mode_id)["needs"]:
		if not need in feats:
			missing.append(need)
	var reason := ""
	if not missing.is_empty():
		reason = "Não serve: " + BuiltinContent.NEED_REASON[missing[0]]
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
	var f := []
	if lines.has("finish_y") and lines.has("start_y"):
		f.append("finish")
	if not arena_def.get("walls", true):
		f.append("platform")
	var moving := false
	for o in arena_def.get("obstacles", []):
		if o.get("kind") == "spinner":
			moving = true
	if not moving:
		f.append("open")
	return f


func new_arena() -> Dictionary:
	return {"id": "", "name": "Minha arena", "floor": "#BDF2D5", "features": ["finish", "open"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": []},
		"lines": {"start_y": 14.0, "finish_y": 2.0}}


func save_arena(a: Dictionary) -> String:
	var aa := a.duplicate(true)
	if str(aa.get("id", "")) == "":
		aa["id"] = "a-%d-%d" % [Time.get_unix_time_from_system(), randi() % 10000]
	aa.erase("builtin")
	aa["features"] = arena_features(aa["arena"], aa.get("lines", {}))
	_user_arenas[aa["id"]] = aa
	save()
	changed.emit("arenas")
	return aa["id"]


func _is_builtin_arena(id: String) -> bool:
	for a in BuiltinContent.ARENAS:
		if a["id"] == id:
			return true
	return false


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
func build_config(roster: Array, mode_id: String, params: Dictionary, arena_id: String, match_seed: int,
		title := "", subtitle := "") -> Dictionary:
	var m := mode(mode_id)
	var p := mode_defaults(mode_id)
	p.merge(params, true)
	var a := arena(arena_id)
	if a.is_empty() or not arena_fit(a, mode_id)["ok"]:
		var fits := arenas_for_mode(mode_id)
		a = fits[0] if not fits.is_empty() else arenas()[0]
	var arena_def: Dictionary = a["arena"].duplicate(true)
	var lines: Dictionary = a.get("lines", {})
	var mode_def := {"kind": m["kind"], "max_seconds": float(p["max_seconds"])}
	match m["kind"]:
		"race":
			mode_def["start_y"] = lines.get("start_y", 14.5)
			mode_def["finish_y"] = lines.get("finish_y", 1.5)
			var obs: Array = arena_def["obstacles"]
			if p["obstacles"] == "poucos":
				var kept := []
				for i in obs.size():
					if i % 2 == 0:
						kept.append(obs[i])
				arena_def["obstacles"] = kept
			elif p["obstacles"] == "muitos":
				arena_def["obstacles"] = obs + _extra_bumpers(arena_def, lines)
		"last_standing":
			mode_def["platform_radius"] = {"pequeno": 3.2, "medio": 4.0, "grande": 4.4}[p["platform"]]
			mode_def["min_platform_radius"] = 1.3
			mode_def["shrink_start"] = float(p["shrink_start"])
		"red_light":
			mode_def["start_y"] = lines.get("start_y", 14.0)
			mode_def["finish_y"] = lines.get("finish_y", 3.0)
			var red: Array = {"curto": [1.0, 2.0], "normal": [1.5, 3.0], "longo": [2.5, 4.0]}[p["red_length"]]
			mode_def["red_min"] = red[0]
			mode_def["red_max"] = red[1]
			mode_def["move_tolerance"] = {"bonzinho": 0.55, "normal": 0.35, "rigoroso": 0.2}[p["tolerance"]]
	var comps := []
	for i in roster.size():
		var c := competitor(str(roster[i]))
		if c.is_empty():
			continue
		comps.append(to_sim_competitor(c, a.get("bounce", 0.3), bool(p.get("chaos_boost", false))))
	return {
		"seed": match_seed,
		"title": title if title != "" else m["name"],
		"subtitle": subtitle if subtitle != "" else m["tagline"],
		"mode_id": mode_id,
		"arena_id": a["id"],
		"arena_name": a["name"],
		"floor": a.get("floor", "#BDF2D5"),
		"podium": int(p["podium"]),
		"arena": arena_def,
		"mode": mode_def,
		"competitors": comps,
	}


const _SIM_SHAPE := {"circulo": "circle", "hexagono": "circle", "quadrado": "box", "capsula": "box", "triangulo": "triangle"}

func to_sim_competitor(c: Dictionary, arena_bounce := 0.3, chaos_boost := false) -> Dictionary:
	var at: Dictionary = c.get("attrs", {})
	var pe: Dictionary = c.get("personality", {})
	var bounce := lerpf(0.1, 0.85, at.get("bounce", 0.5))
	return {
		"id": c["id"], "name": c["name"], "color": c["color"],
		"shape": _SIM_SHAPE.get(c.get("shape", "circulo"), "circle"),
		"look": c.get("shape", "circulo"),
		"size": lerpf(0.36, 0.56, at.get("size", 0.5)),
		"speed": lerpf(2.2, 4.0, at.get("speed", 0.5)),
		"density": lerpf(0.6, 1.8, at.get("weight", 0.5)),
		"friction": lerpf(0.1, 0.9, at.get("friction", 0.5)),
		"accel": lerpf(0.6, 1.6, at.get("accel", 0.5)),
		"bounce": maxf(bounce, arena_bounce) if arena_bounce > 0.5 else bounce,
		"personality": {
			"aggression": pe.get("aggression", 0.5),
			"caution": pe.get("caution", 0.5),
			"reaction": 1.0 - float(pe.get("reaction", 0.5)),
			"chaos": clampf(float(pe.get("chaos", 0.3)) + (0.3 if chaos_boost else 0.0), 0.0, 1.0),
		},
	}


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
