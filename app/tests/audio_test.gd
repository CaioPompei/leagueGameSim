extends SceneTree
## Headless test of the match audio: loads the clip bank, mixes one match of each mode offline,
## checks length, loudness and that the live planner yields the same cues. Run with:
##   godot --headless --path app --script res://tests/audio_test.gd


func _initialize() -> void:
	var failures := 0
	if not ClassDB.class_exists("MatchAudio"):
		push_error("MatchAudio did not load")
		quit(1)
		return
	var audio: RefCounted = ClassDB.instantiate("MatchAudio")
	if not audio.load_bank("res://audio/bank.json"):
		push_error("bank: %s" % audio.get_last_error())
		quit(1)
		return
	for mode_id in ["race", "last_standing", "red_light"]:
		var cfg: Dictionary = load("res://scripts/content.gd").build_config(mode_id, 6, 4242, false)
		var sim: RefCounted = ClassDB.instantiate("ArenaSim")
		sim.setup(cfg)
		var live: RefCounted = ClassDB.instantiate("MatchAudio")
		live.load_bank("res://audio/bank.json")
		live.begin_live(cfg)
		var live_cues := []
		var cursor := 0
		live_cues.append_array(live.feed_live(sim.get_events_since(0), 0)["cues"])
		cursor = sim.get_event_count()
		while not sim.is_done() and sim.get_tick() < 60 * 300:
			sim.step(1)
			var evs: Array = sim.get_events_since(cursor)
			cursor += evs.size()
			live_cues.append_array(live.feed_live(evs, sim.get_tick())["cues"])
		var frames: int = sim.get_tick() + 1
		var t0 := Time.get_ticks_msec()
		var pcm: PackedByteArray = audio.render(cfg, sim.get_events_since(0), frames)
		var ms := Time.get_ticks_msec() - t0
		var stats: Dictionary = audio.get_last_stats()
		var plan: Dictionary = audio.get_last_plan()
		var ok: bool = pcm.size() == frames * 800 * 4 and absf(stats["lufs"] + 14.0) < 1.0 and stats["cues_missing"] == 0
		var same: bool = plan["cues"].size() == live_cues.size()
		for i in range(mini(plan["cues"].size(), live_cues.size())):
			var a: Dictionary = plan["cues"][i]
			var b: Dictionary = live_cues[i]
			if a["tick"] != b["tick"] or a["group"] != b["group"] or a["variant"] != b["variant"]:
				same = false
		print("%s %-14s %.1f s video, %d cues, %.1f LUFS, peak %.2f dBFS, mixed in %d ms, live plan %s" % [
			"ok  " if ok and same else "FAIL", mode_id, frames / 60.0, plan["cues"].size(), stats["lufs"],
			stats["peak_db"], ms, "matches" if same else "DIFFERS"])
		if not (ok and same):
			failures += 1
	# The preview builds AudioStreamWAV objects from the same files.
	var bytes := FileAccess.get_file_as_bytes("res://audio/sfx/poof_1.wav")
	var stream := AudioStreamWAV.load_from_buffer(bytes)
	if stream == null or stream.get_length() < 0.3:
		push_error("AudioStreamWAV.load_from_buffer failed")
		failures += 1
	quit(1 if failures > 0 else 0)
