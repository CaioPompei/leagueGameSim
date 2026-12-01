extends SceneTree
## Plays an embedded match (like the Simulação screen does) and checks the live sound fires.
##   godot --headless --path app --script res://tests/sound_live_test.gd

var m: Control
var frames := 0
var played := 0
var music_on := false


func _initialize() -> void:
	m = load("res://scripts/match.gd").new()
	m.cfg = load("res://scripts/content.gd").build_config("race", 6, 7, false) if ResourceLoader.exists("res://scripts/content.gd") else {}
	m.embedded = true
	root.add_child(m)


func _process(_delta: float) -> bool:
	frames += 1
	if m.sound:
		for p in m.sound.sfx:
			if p.playing:
				played += 1
		for p in m.sound.music:
			if p.playing and p.volume_db > -60.0:
				music_on = true
	if frames == 1200:
		print("sound node: %s  enabled: %s  sfx voice-frames playing: %d  music audible: %s  tick %d" % [
			m.sound != null, m.sound.enabled if m.sound else false, played, music_on, m.sim.get_tick()])
		quit(0 if played > 0 and music_on else 1)
	return false
