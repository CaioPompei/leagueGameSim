class_name ContentBridge
extends RefCounted
## Converts between the engine's content documents (app/content/*.json, see the README section
## "Content (JSON)") and the dictionaries the screens use (see Repo for that contract).
## Pure functions: no state, no I/O.

const UI_TO_SIM_SHAPE := {"circulo": "circle", "hexagono": "circle", "quadrado": "box", "capsula": "box", "triangulo": "triangle"}
const SIM_TO_UI_SHAPE := {"circle": "circulo", "box": "quadrado", "triangle": "triangulo", "image": "circulo"}
const SHAPE_TAG := "forma-"
## Competitors with this tag are the app's cast. The engine's test competitors don't carry it.
const CAST_TAG := "elenco"

## Ranges the 0..1 sliders map to. Same numbers the generated cast files were made with.
const RANGE := {
	"size": [0.36, 0.56], "speed": [2.2, 4.0], "weight": [0.6, 1.8],
	"bounce": [0.1, 0.85], "friction": [0.1, 0.9], "accel": [0.6, 1.6],
}

## Floor colours for arenas that only name a ground.
const GROUND := {"sand": "#FFE7D1", "grass": "#BDF2D5", "ice": "#D6ECFC", "night": "#241133"}
const VOID_FLOOR := "#3B3550"

## Old arena ids (before content moved to JSON) and what replaced them.
const LEGACY_ARENA := {"pista-confete": "pista_maluca", "ringue-encolhe": "ringue", "corredor-largo": "campo_aberto"}


static func _to(key: String, t: float) -> float:
	var r: Array = RANGE[key]
	return snappedf(lerpf(r[0], r[1], clampf(t, 0.0, 1.0)), 0.001)


static func _from(key: String, v: float) -> float:
	var r: Array = RANGE[key]
	return clampf(snappedf(inverse_lerp(r[0], r[1], v), 0.01), 0.0, 1.0)


# ------------------------------------------------------------------ competitors
static func competitor_to_doc(c: Dictionary, version: int, author: String) -> Dictionary:
	var at: Dictionary = c.get("attrs", {})
	var pe: Dictionary = c.get("personality", {})
	var shape := str(c.get("shape", "circulo"))
	var doc := {
		"schemaVersion": 1, "type": "competitor", "id": str(c["id"]), "version": version,
		"authorId": author, "name": str(c.get("name", "?")).left(40),
		"tags": [CAST_TAG, SHAPE_TAG + shape],
		"look": {"shape": UI_TO_SIM_SHAPE.get(shape, "circle"), "color": _hex(str(c.get("color", "#FFC531"))), "face": "default"},
		"body": {
			"size": _to("size", at.get("size", 0.5)), "density": _to("weight", at.get("weight", 0.5)),
			"bounce": _to("bounce", at.get("bounce", 0.5)), "friction": _to("friction", at.get("friction", 0.5)),
		},
		"stats": {"speed": _to("speed", at.get("speed", 0.5)), "accel": _to("accel", at.get("accel", 0.5))},
		"personality": {
			"aggression": snappedf(float(pe.get("aggression", 0.5)), 0.01),
			"caution": snappedf(float(pe.get("caution", 0.5)), 0.01),
			"reaction": snappedf(1.0 - float(pe.get("reaction", 0.5)), 0.01),
			"chaos": snappedf(float(pe.get("chaos", 0.3)), 0.01),
			"greed": snappedf(float(pe.get("greed", 0.5)), 0.01),
		},
	}
	if str(c.get("archetype", "")) != "":
		doc["character"] = {"archetype": str(c["archetype"])}
	return doc


static func doc_to_competitor(doc: Dictionary) -> Dictionary:
	var look: Dictionary = doc.get("look", {})
	var body: Dictionary = doc.get("body", {})
	var st: Dictionary = doc.get("stats", {})
	var pe: Dictionary = doc.get("personality", {})
	var shape: String = SIM_TO_UI_SHAPE.get(str(look.get("shape", "circle")), "circulo")
	for t in doc.get("tags", []):
		if str(t).begins_with(SHAPE_TAG):
			shape = str(t).trim_prefix(SHAPE_TAG)
	return {
		"id": doc["id"], "version": int(doc.get("version", 1)), "name": doc.get("name", "?"),
		"shape": shape, "color": str(look.get("color", "#FFC531")).to_upper(),
		"attrs": {
			"speed": _from("speed", st.get("speed", 3.1)), "weight": _from("weight", body.get("density", 1.2)),
			"size": _from("size", body.get("size", 0.46)), "bounce": _from("bounce", body.get("bounce", 0.47)),
			"friction": _from("friction", body.get("friction", 0.5)), "accel": _from("accel", st.get("accel", 1.1)),
		},
		"personality": {
			"aggression": float(pe.get("aggression", 0.5)), "caution": float(pe.get("caution", 0.5)),
			"greed": float(pe.get("greed", 0.5)), "reaction": 1.0 - float(pe.get("reaction", 0.5)),
			"chaos": float(pe.get("chaos", 0.3)),
		},
		"archetype": str(doc.get("character", {}).get("archetype", "")),
	}


static func is_cast(doc: Dictionary) -> bool:
	return CAST_TAG in doc.get("tags", [])


# ------------------------------------------------------------------ arenas
static func doc_to_arena(doc: Dictionary) -> Dictionary:
	var size: Dictionary = doc.get("size", {})
	var obstacles := []
	var lines := {}
	var platform := {}
	for p in doc.get("pieces", []):
		match str(p.get("kind", "")):
			"spawn":
				lines["start_y"] = float(p["y"])
			"finish":
				lines["finish_y"] = float(p["y"])
			"platform":
				platform = {"x": float(p.get("x", 4.5)), "y": float(p.get("y", 8.0)), "radius": float(p.get("radius", 4.0))}
			_:
				obstacles.append((p as Dictionary).duplicate(true))
	var walls := bool(doc.get("walls", true))
	var decor: Dictionary = doc.get("decor", {})
	var floor_col: String = decor.get("color", VOID_FLOOR if not walls else GROUND.get(str(decor.get("ground", "")), "#BDF2D5"))
	var a := {
		"id": doc["id"], "version": int(doc.get("version", 1)), "name": doc.get("name", "?"),
		"description": doc.get("description", ""), "floor": floor_col.to_upper(),
		"arena": {"width": float(size.get("width", 9)), "height": float(size.get("height", 16)),
			"view": doc.get("view", "top"), "walls": walls, "obstacles": obstacles},
		"lines": lines, "modes": (doc.get("supportedModes", []) as Array).duplicate(),
	}
	if not platform.is_empty():
		a["platform"] = platform
	a["features"] = features(a)
	return a


## What an arena offers, in the words of the UI ("finish", "platform", "open").
static func features(a: Dictionary) -> Array:
	var f := []
	var lines: Dictionary = a.get("lines", {})
	var arena_def: Dictionary = a.get("arena", {})
	if lines.has("finish_y") and lines.has("start_y"):
		f.append("finish")
	if a.has("platform") or not arena_def.get("walls", true):
		f.append("platform")
	var moving := false
	for o in arena_def.get("obstacles", []):
		if o.get("kind") == "spinner":
			moving = true
	if not moving:
		f.append("open")
	return f


## The UI's piece names for what a mode document requires.
static func needs_of(mode_doc: Dictionary) -> Array:
	var out := []
	for r in mode_doc.get("requires", []):
		var n := "platform" if str(r) == "platform" else "finish"
		if not n in out:
			out.append(n)
	return out


static func arena_to_doc(a: Dictionary, version: int, author: String, modes: Array) -> Dictionary:
	var arena_def: Dictionary = a.get("arena", {})
	var lines: Dictionary = a.get("lines", {})
	var pieces := []
	if lines.has("start_y") and lines.has("finish_y"):
		pieces.append({"kind": "spawn", "y": float(lines["start_y"])})
		pieces.append({"kind": "finish", "y": float(lines["finish_y"])})
	var walls := bool(arena_def.get("walls", true))
	if a.has("platform"):
		var p: Dictionary = a["platform"]
		pieces.append({"kind": "platform", "x": p["x"], "y": p["y"], "radius": p["radius"]})
	elif not walls:
		pieces.append({"kind": "platform", "x": float(arena_def.get("width", 9)) / 2.0,
			"y": float(arena_def.get("height", 16)) / 2.0, "radius": 4.0})
	for o in arena_def.get("obstacles", []):
		pieces.append(_clean_piece(o))
	var doc := {
		"schemaVersion": 1, "type": "arena", "id": str(a["id"]), "version": version, "authorId": author,
		"name": str(a.get("name", "Arena")).left(40),
		"size": {"width": float(arena_def.get("width", 9)), "height": float(arena_def.get("height", 16))},
		"view": arena_def.get("view", "top"), "walls": walls, "pieces": pieces,
		"supportedModes": modes, "decor": {"color": _hex(str(a.get("floor", "#BDF2D5")))},
	}
	if str(a.get("description", "")) != "":
		doc["description"] = str(a["description"]).left(280)
	return doc


const _PIECE_KEYS := {
	"wall": ["x", "y", "w", "h", "angle", "bounce"],
	"bumper": ["x", "y", "radius", "bounce", "strength"],
	"spinner": ["x", "y", "w", "h", "angle", "spin", "bounce"],
}

static func _clean_piece(o: Dictionary) -> Dictionary:
	var kind := str(o.get("kind", "bumper"))
	var out := {"kind": kind}
	for k in _PIECE_KEYS.get(kind, []):
		if o.has(k):
			out[k] = snappedf(float(o[k]), 0.001)
	if out.has("bounce"):
		out["bounce"] = clampf(out["bounce"], 0.0, 1.0)  # the editor's "Força" goes past 1; the engine caps it
	for k in ["w", "h"]:
		if out.has(k):
			out[k] = maxf(out[k], 0.05)
	return out


static func _hex(c: String) -> String:
	return "#" + Color(c).to_html(false).to_upper()


## Documents compared without their version and author, to know if an edit changed anything.
static func same_content(a: Dictionary, b: Dictionary) -> bool:
	var x: Dictionary = JSON.parse_string(JSON.stringify(a))
	var y: Dictionary = JSON.parse_string(JSON.stringify(b))
	for d in [x, y]:
		for k in ["version", "authorId", "$schema"]:
			d.erase(k)
	return JSON.stringify(x, "", true) == JSON.stringify(y, "", true)
