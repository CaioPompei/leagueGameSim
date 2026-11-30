extends SceneTree
## Headless smoke test: loads the GDExtension, plays one match of each mode and prints the
## result hash. Run with:
##   godot --headless --path app --script res://tests/smoke_test.gd


func _initialize() -> void:
	if not ClassDB.class_exists("ArenaSim"):
		push_error("ArenaSim did not load")
		quit(1)
		return
	var failures := 0
	for mode_id in ["race", "last_standing", "red_light"]:
		var cfg: Dictionary = load("res://scripts/content.gd").build_config(mode_id, 6, 12345, false)
		var sim: RefCounted = ClassDB.instantiate("ArenaSim")
		if not sim.setup(cfg):
			failures += 1
			continue
		var guard := 0
		while not sim.is_done() and guard < 60 * 300:
			sim.step(60)
			guard += 60
		var winner: int = sim.get_winner()
		var ok: bool = sim.is_done() and winner >= 0
		print("%s %-14s ticks=%d winner=%s hash=%s events=%d" % [
			"ok  " if ok else "FAIL", mode_id, sim.get_tick(),
			cfg["competitors"][winner]["name"] if winner >= 0 else "-",
			sim.get_state_hash(), sim.get_event_count()])
		if not ok:
			failures += 1
	var ranker: RefCounted = ClassDB.instantiate("ArenaSim")
	var ranked: Array = ranker.rank_seeds(load("res://scripts/content.gd").build_config("race", 6, 1, false), 1, 5)
	print("best seed of 5: %s" % str(ranked[0]) if not ranked.is_empty() else "rank_seeds returned nothing")
	if ranked.is_empty():
		failures += 1
	# The video encoder is registered on every platform (it only encodes on Android).
	if not ClassDB.class_exists("VideoEncoder"):
		push_error("VideoEncoder did not load")
		failures += 1
	else:
		var enc: RefCounted = ClassDB.instantiate("VideoEncoder")
		print("VideoEncoder loaded, hardware encoding supported here: %s" % enc.is_supported())
	quit(1 if failures > 0 else 0)
