extends SceneTree
## Plays a looping clip set up like the match music and lets it wrap many times. Run it under
## valgrind to check the mixer never reads past the sample data (it crashed Android when it did):
##   valgrind godot --headless --audio-driver Dummy --path app --script res://tests/loop_bounds_test.gd

var t0 := -1
var p: AudioStreamPlayer


func _initialize() -> void:
	var s := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes("res://audio/sfx/countdown.wav"))
	MatchSound.set_whole_loop(s)
	print("frames %d loop_end %d" % [MatchSound._frame_count(s), s.loop_end])
	if s.loop_end >= MatchSound._frame_count(s):
		print("FAIL: loop_end must be the last frame")
		quit(1)
		return
	p = AudioStreamPlayer.new()
	p.stream = s
	root.add_child(p)
	p.play.call_deferred()


func _process(_delta: float) -> bool:
	if t0 < 0:
		t0 = Time.get_ticks_msec()
	return Time.get_ticks_msec() - t0 > 10000
