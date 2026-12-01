extends Node
## Plays many matches through the app's own match screen: every mode, arena, option and roster size.
##   godot --headless --path app res://tests/stress_match.tscn

const MatchScript := preload("res://scripts/match.gd")
var cases: Array = []
var idx := 0
var m: Control
var frames := 0

func _ready() -> void:
	var cast := Repo.competitors()
	var ids := []
	for c in cast:
		ids.append(c["id"])
	print("cast: ", ids.size(), " arenas: ", Repo.arenas().size())
	var seed := 1
	for mode in Repo.modes():
		var mid: String = mode["id"]
		for a in Repo.arenas_for_mode(mid):
			for p in mode["params"]:
				for opt in _options(p):
					for n in [2, 4, ids.size()]:
						seed += 7
						cases.append({"mode": mid, "arena": a["id"], "params": {p["key"]: opt}, "roster": ids.slice(0, n), "seed": seed})
	print("cases: ", cases.size())
	_next()

func _options(p: Dictionary) -> Array:
	match p["type"]:
		"stepper": return [p["min"], p["max"]]
		"toggle": return [false, true]
	return p.get("options", [])


func _next() -> void:
	if m:
		m.queue_free()
		m = null
	if idx >= cases.size():
		print("STRESS DONE ", idx)
		get_tree().quit(0)
		return
	var c: Dictionary = cases[idx]
	idx += 1
	var cfg := Repo.build_config(c["roster"], c["mode"], c["params"], c["arena"], c["seed"])
	cfg["trash_talk"] = idx % 2 == 0
	m = MatchScript.new()
	m.cfg = cfg
	m.embedded = true
	m.size = Vector2(1080, 1920)
	add_child(m)
	frames = 0
	if idx % 3 == 0:
		m.speed = 2.0

func _process(_d: float) -> void:
	if m == null:
		return
	frames += 1
	for i in 4:
		m._advance(SimC.DT)
		m._sync_clock(SimC.DT)
	if idx % 5 == 0 and frames == 30:
		m.skip_to_end()
	if frames > 20000:
		print("STUCK ", idx)
		get_tree().quit(2)
		return
	if m.sim.is_done() and frames > 5:
		print("ok %d %s %s %s n=%d ticks=%d" % [idx, cases[idx-1]["mode"], cases[idx-1]["arena"], cases[idx-1]["params"], cases[idx-1]["roster"].size(), m.sim.get_tick()])
		_next()
