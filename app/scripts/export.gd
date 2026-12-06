extends Control
## Renders a match off screen, frame by frame, at 1080x1920 / 60 fps and encodes it to MP4.
##
## Each video frame is exactly one sim tick (1/60 s), however long the device takes to draw it.
## The match runs inside a SubViewport in export mode; every engine iteration:
##   1. process_frame signal: the match advances one tick (labels and drawings are queued),
##   2. Godot flushes the queued updates,
##   3. _process (this node, last): RenderingServer.force_draw() renders the SubViewport and the
##      frame goes to the encoder (GPU texture on Android, Image copy elsewhere).
## Godot's render loop is switched off meanwhile and the window is only presented a few times a
## second for the progress bar, so the export is not tied to the screen's refresh rate.
##
## Sound: before the first frame, MatchAudio mixes the whole soundtrack offline from the match's
## event log (music stems + effects, -14 LUFS), 800 samples per frame at 48 kHz, so an event on
## tick t sounds on the first sample of frame t. The PCM goes to the encoder (AAC track muxed by
## MediaCodec on Android; ffmpeg's AAC encoder on desktop).

const W := 1080
const H := 1920
const FPS := 60
const BITRATE := 12_000_000
const TAIL_SECONDS := 2.5    # keeps the winner and the results card on screen after the match
## The video opens this long before "JÁ!": the rest of the countdown (everyone holding still) is
## simulated but not recorded, so there is movement within the first second. Short-video viewers
## decide in the first 1-3 s; motion onset captures attention, a still frame does not.
const OPENING_LEAD_SECONDS := 1.0
const AUDIO_FADE_IN_SECONDS := 0.08  # avoids a click where the cut lands in the pre-start bed
const BENCH_SECONDS := 60.0
const MAX_SECONDS := 300.0
const UI_REFRESH_MSEC := 250
const LOG_PATH := "user://exports/benchmarks.jsonl"
const AUDIO_RATE := 48000
const AUDIO_CHANNELS := 2
const AUDIO_BITRATE := 192_000

## Emitted with the report when the file is done (or failed / was cancelled), for app screens
## that host the exporter and draw their own progress.
signal finished(report: Dictionary)

enum Backend { NONE, NATIVE_SURFACE, NATIVE_BUFFER, FFMPEG }
const BACKEND_NAMES := ["none", "mediacodec-surface", "mediacodec-buffer", "ffmpeg-libx264"]

var cfg: Dictionary
var benchmark := false
var input_mode := 0
var viewport: SubViewport
var match_node: Control
var backend := Backend.NONE
var encoder: RefCounted
var ffmpeg_pipe: FileAccess
var ffmpeg_pid := -1
var file_name := ""
var out_path := ""
var events: Array = []          # the match's full event log, from the headless count run
var audio_pcm := PackedByteArray()
var audio_info := {}
var audio_path := ""            # raw PCM handed to ffmpeg on desktop

var total_frames := 0
var match_frames := 0
var skip_frames := 0            # countdown ticks simulated before the first recorded frame
var frame := 0
var running := false
var cancelled := false
var present_this_frame := false
var last_present_msec := 0
var t_start := 0
var t_update := 0
var t_render := 0
var t_encode := 0
var saved_low_proc := false
var saved_low_proc_sleep := 6900

var title_label: Label
var progress: ProgressBar
var status_label: Label
var preview: TextureRect
var stats_label: Label
var buttons: HBoxContainer


func _ready() -> void:
	theme = Game.make_theme()
	process_priority = 1000  # after every other node, so the frame is complete when we draw it
	set_process(false)
	benchmark = Game.export_benchmark
	input_mode = Game.export_input
	Game.export_benchmark = false
	cfg = (Game.config if not Game.config.is_empty() else Game.make_config()).duplicate(true)
	_build_ui()
	if not Game.extension_available():
		_fail(tr("ArenaSim extension missing"))
		return
	await get_tree().process_frame
	_start()


# ------------------------------------------------------------------ start
func _start() -> void:
	_count_frames()
	file_name = "%s_%d%s.mp4" % [cfg["mode"]["kind"], int(cfg["seed"]), "_bench" if benchmark else ""]
	DirAccess.make_dir_recursive_absolute("user://exports")
	out_path = ProjectSettings.globalize_path("user://exports".path_join(file_name))

	_render_audio()
	encoder = Game.new_encoder()
	if encoder != null and encoder.is_supported():
		if not audio_pcm.is_empty() and encoder.has_method("set_audio"):
			encoder.set_audio(audio_pcm, AUDIO_RATE, AUDIO_CHANNELS, AUDIO_BITRATE)
		if not encoder.begin(out_path, W, H, FPS, BITRATE, input_mode):
			_fail(tr("Could not start the video encoder: %s") % encoder.get_last_error())
			return
		backend = Backend.NATIVE_SURFACE if encoder.uses_surface() else Backend.NATIVE_BUFFER
	elif _start_ffmpeg():
		backend = Backend.FFMPEG
	else:
		_fail(tr("No video encoder on this platform (on desktop, install ffmpeg)."))
		return

	viewport = SubViewport.new()
	viewport.size = Vector2i(W, H)
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	match_node = load("res://scenes/match.tscn").instantiate()
	match_node.export_mode = true
	match_node.cfg = cfg
	viewport.add_child(match_node)
	for i in skip_frames:  # the countdown before the opening: simulated, not recorded
		match_node.advance_frame(SimC.DT)
	preview.texture = viewport.get_texture()

	title_label.text = tr("Benchmark: rendering 60 s of video") if benchmark else tr("Rendering video")
	status_label.text = ""
	frame = 0
	t_update = 0
	t_render = 0
	t_encode = 0
	_enter_fast_loop()
	running = true
	t_start = Time.get_ticks_usec()
	get_tree().process_frame.connect(_on_process_frame)
	set_process(true)


## The sim is deterministic, so a headless run tells exactly how many frames the match lasts.
func _count_frames() -> void:
	var sim: RefCounted = Game.new_sim()
	sim.setup(cfg)
	var limit := int(MAX_SECONDS * FPS)
	while not sim.is_done() and sim.get_tick() < limit:
		sim.step(600)
	match_frames = sim.get_tick() + 1  # frame 0 is the initial state
	events = sim.get_events_since(0)
	skip_frames = maxi(0, _go_tick() - int(round(OPENING_LEAD_SECONDS * FPS)))
	if benchmark:
		total_frames = int(BENCH_SECONDS * FPS)
	else:
		total_frames = mini(match_frames - skip_frames + int(TAIL_SECONDS * FPS), limit)


## Tick of the start signal ("JÁ!"): the first phase change to running (or to green light).
func _go_tick() -> int:
	for e in events:
		if int(e["type"]) == SimC.Ev.PHASE_CHANGE:
			var p := int(e["extra"])
			if p == SimC.Phase.RUNNING or p == SimC.Phase.GREEN:
				return int(e["tick"])
	return 0


## Mixes the soundtrack for exactly total_frames frames. Without the extension's MatchAudio or the
## clips the video is still exported, silent.
func _render_audio() -> void:
	audio_pcm = PackedByteArray()
	audio_info = {"ok": false}
	if not ClassDB.class_exists("MatchAudio"):
		audio_info["error"] = "MatchAudio missing"
		return
	var t0 := Time.get_ticks_usec()
	var mixer: RefCounted = ClassDB.instantiate("MatchAudio")
	if not mixer.load_bank("res://audio/bank.json"):
		audio_info["error"] = mixer.get_last_error()
		return
	var preset: Variant = cfg.get("video_preset", {})
	if preset is Dictionary and preset.get("audio") is Dictionary:
		mixer.set_mix(preset["audio"])
	# Mixed from tick 0 like the match, then the skipped countdown is cut off the front.
	audio_pcm = mixer.render(cfg, events, total_frames + skip_frames)
	var frame_bytes := (AUDIO_RATE / FPS) * AUDIO_CHANNELS * 2
	if skip_frames > 0 and audio_pcm.size() > skip_frames * frame_bytes:
		audio_pcm = audio_pcm.slice(skip_frames * frame_bytes)
		_fade_in(audio_pcm, int(AUDIO_FADE_IN_SECONDS * AUDIO_RATE))
	audio_info = mixer.get_last_stats()
	audio_info["ok"] = audio_pcm.size() == total_frames * (AUDIO_RATE / FPS) * AUDIO_CHANNELS * 2
	audio_info["mix_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)


## Linear fade over the first `samples` stereo s16 samples, in place.
static func _fade_in(pcm: PackedByteArray, samples: int) -> void:
	for i in mini(samples, pcm.size() / (AUDIO_CHANNELS * 2)):
		var g := float(i) / samples
		for c in AUDIO_CHANNELS:
			var at := (i * AUDIO_CHANNELS + c) * 2
			pcm.encode_s16(at, int(pcm.decode_s16(at) * g))


func _enter_fast_loop() -> void:
	saved_low_proc = OS.low_processor_usage_mode
	saved_low_proc_sleep = OS.low_processor_usage_mode_sleep_usec
	# Low-processor mode without sleep: the engine only presents the window when something
	# changed after drawing, which never happens here except on progress frames.
	OS.low_processor_usage_mode = true
	OS.low_processor_usage_mode_sleep_usec = 0
	RenderingServer.render_loop_enabled = false


func _exit_fast_loop() -> void:
	RenderingServer.render_loop_enabled = true
	OS.low_processor_usage_mode = saved_low_proc
	OS.low_processor_usage_mode_sleep_usec = saved_low_proc_sleep


# ------------------------------------------------------------------ per frame
func _on_process_frame() -> void:
	if not running:
		return
	var t0 := Time.get_ticks_usec()
	if frame > 0:
		match_node.advance_frame(SimC.DT)
	var now := Time.get_ticks_msec()
	present_this_frame = now - last_present_msec >= UI_REFRESH_MSEC or frame == total_frames - 1
	if present_this_frame:
		last_present_msec = now
		_update_progress()
	t_update += Time.get_ticks_usec() - t0


func _process(_delta: float) -> void:
	if not running:
		return
	var t0 := Time.get_ticks_usec()
	RenderingServer.force_draw(present_this_frame, SimC.DT)
	var t1 := Time.get_ticks_usec()
	var ok := true
	var err := ""
	match backend:
		Backend.NATIVE_SURFACE:
			var tex_rid := RenderingServer.viewport_get_texture(viewport.get_viewport_rid())
			ok = encoder.push_texture(RenderingServer.texture_get_native_handle(tex_rid), frame)
		Backend.NATIVE_BUFFER:
			ok = encoder.push_image(viewport.get_texture().get_image(), frame)
		Backend.FFMPEG:
			var img := viewport.get_texture().get_image()
			if img.get_format() != Image.FORMAT_RGBA8:
				img.convert(Image.FORMAT_RGBA8)
			ffmpeg_pipe.store_buffer(img.get_data())
			ok = ffmpeg_pipe.get_error() == OK
			if not ok:
				err = tr("ffmpeg stopped accepting frames")
	if not ok and err == "" and encoder != null:
		err = encoder.get_last_error()
	t_render += t1 - t0
	t_encode += Time.get_ticks_usec() - t1
	frame += 1
	if not ok:
		_finish(err)
	elif cancelled or frame >= total_frames:
		_finish("")


func _update_progress() -> void:
	progress.value = 100.0 * frame / maxf(total_frames, 1)
	var elapsed := (Time.get_ticks_usec() - t_start) / 1_000_000.0
	var video_s := float(frame) / FPS
	status_label.text = tr("%.1f s of %.1f s  ·  %.1fx real time") % [
		video_s, float(total_frames) / FPS, video_s / maxf(elapsed, 0.001)]


# ------------------------------------------------------------------ finish
func _finish(error: String) -> void:
	running = false
	set_process(false)
	if get_tree().process_frame.is_connected(_on_process_frame):
		get_tree().process_frame.disconnect(_on_process_frame)
	var render_us := Time.get_ticks_usec() - t_start
	_exit_fast_loop()
	status_label.text = tr("Finishing the file…")

	var info := {}
	var t_fin := Time.get_ticks_usec()
	if backend == Backend.NATIVE_SURFACE or backend == Backend.NATIVE_BUFFER:
		info = encoder.finish()
		if error == "" and not info.get("ok", false):
			error = String(info.get("error", "encoder error"))
	elif backend == Backend.FFMPEG:
		ffmpeg_pipe.close()
		var waited := 0
		while OS.is_process_running(ffmpeg_pid) and waited < 600:
			await get_tree().create_timer(0.1).timeout
			waited += 1
		if error == "" and not FileAccess.file_exists(out_path):
			error = tr("ffmpeg did not write the file")
		if audio_path != "":
			DirAccess.remove_absolute(audio_path)
	var finish_us := Time.get_ticks_usec() - t_fin
	var wall_us := render_us + finish_us

	if cancelled and error == "":
		error = tr("Cancelled")
	var size := 0
	if FileAccess.file_exists(out_path):
		var f := FileAccess.open(out_path, FileAccess.READ)
		if f:
			size = f.get_length()

	var video_s := float(frame) / FPS
	var wall_s := wall_us / 1_000_000.0
	var n := maxf(frame, 1)
	var report := {
		"ok": error == "",
		"error": error,
		"benchmark": benchmark,
		"backend": BACKEND_NAMES[backend],
		"mode": cfg["mode"]["kind"],
		"seed": int(cfg["seed"]),
		"competitors": cfg["competitors"].size(),
		"width": W, "height": H, "fps": FPS, "bitrate": BITRATE,
		"frames": frame,
		"match_frames": match_frames,
		"skipped_frames": skip_frames,
		"video_seconds": snappedf(video_s, 0.01),
		"wall_seconds": snappedf(wall_s, 0.01),
		"realtime_factor": snappedf(video_s / maxf(wall_s, 0.001), 0.01),
		"ms_per_frame": snappedf(wall_us / 1000.0 / n, 0.01),
		"update_ms": snappedf(t_update / 1000.0 / n, 0.01),
		"render_ms": snappedf(t_render / 1000.0 / n, 0.01),
		"encode_ms": snappedf(t_encode / 1000.0 / n, 0.01),
		"finish_ms": snappedf(finish_us / 1000.0, 0.1),
		"file_bytes": size,
		"file": out_path,
		"encoder": info,
		"audio": audio_info,
		"device": {
			"os": OS.get_name(), "os_version": OS.get_version(), "model": OS.get_model_name(),
			"cpu": OS.get_processor_name(), "cores": OS.get_processor_count(),
			"gpu": RenderingServer.get_video_adapter_name(), "gpu_vendor": RenderingServer.get_video_adapter_vendor(),
			"renderer": RenderingServer.get_current_rendering_driver_name(),
		},
		"engine": Engine.get_version_info()["string"],
		"time": Time.get_datetime_string_from_system(true),
	}
	if error == "" and OS.get_name() == "Android":
		report["gallery_file"] = _copy_to_gallery()
	_log_report(report)
	_show_report(report)
	finished.emit(report)
	if Game.quit_after_export:
		get_tree().quit(0 if report["ok"] else 1)


## Copies the MP4 to Movies/LeagueGameSim so it shows up in the gallery. Android 11+ allows
## this without storage permissions; on older versions the file stays in the app folder.
func _copy_to_gallery() -> String:
	var movies := OS.get_system_dir(OS.SYSTEM_DIR_MOVIES)
	if movies == "":
		return ""
	var dir := movies.path_join("LeagueGameSim")
	DirAccess.make_dir_recursive_absolute(dir)
	var dst := dir.path_join(file_name)
	if DirAccess.copy_absolute(out_path, dst) != OK:
		return ""
	Share.scan(dst)  # indexed now, so it shows in the gallery and can be shared right away
	return dst


func _log_report(report: Dictionary) -> void:
	var line := JSON.stringify(report)
	print("EXPORT_RESULT ", line)
	var f := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE if FileAccess.file_exists(LOG_PATH) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)


# ------------------------------------------------------------------ desktop fallback
func _start_ffmpeg() -> bool:
	if OS.has_feature("mobile") or OS.has_feature("web"):
		return false
	var exe := _find_ffmpeg()
	if exe == "":
		return false
	var args := PackedStringArray([
		"-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", "%dx%d" % [W, H],
		"-r", str(FPS), "-i", "-"])
	audio_path = ""
	if not audio_pcm.is_empty():
		audio_path = out_path.get_basename() + ".pcm"
		var f := FileAccess.open(audio_path, FileAccess.WRITE)
		if f:
			f.store_buffer(audio_pcm)
			f.close()
			args.append_array(["-f", "s16le", "-ar", str(AUDIO_RATE), "-ac", str(AUDIO_CHANNELS), "-i", audio_path,
					"-map", "0:v", "-map", "1:a", "-c:a", "aac", "-b:a", str(AUDIO_BITRATE)])
		else:
			audio_path = ""
	args.append_array(["-c:v", "libx264", "-preset", "veryfast", "-b:v", str(BITRATE),
		"-pix_fmt", "yuv420p", "-movflags", "+faststart", out_path])
	var p := OS.execute_with_pipe(exe, args)
	if p.is_empty():
		return false
	ffmpeg_pipe = p["stdio"]
	ffmpeg_pid = p["pid"]
	return true


func _find_ffmpeg() -> String:
	var from_env := OS.get_environment("FFMPEG")
	if from_env != "":
		return from_env
	var out := []
	var cmd := "where" if OS.get_name() == "Windows" else "which"
	if OS.execute(cmd, ["ffmpeg"], out) == 0 and not out.is_empty():
		return String(out[0]).strip_edges().split("\n")[0].strip_edges()
	return ""


# ------------------------------------------------------------------ UI
func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#1b1a27")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 50
	col.offset_right = -50
	col.offset_top = 70
	col.offset_bottom = -50
	col.add_theme_constant_override("separation", 22)
	add_child(col)

	title_label = _label(tr("Preparing…"), 56, Color.WHITE)
	col.add_child(title_label)
	progress = ProgressBar.new()
	progress.custom_minimum_size = Vector2(0, 46)
	progress.show_percentage = false
	col.add_child(progress)
	status_label = _label("", 32, Color("#c9c6e0"))
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(status_label)

	preview = TextureRect.new()
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(preview)

	stats_label = _label("", 28, Color("#c9c6e0"))
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_label.visible = false
	col.add_child(stats_label)

	buttons = HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 16)
	col.add_child(buttons)
	buttons.add_child(_button(tr("Cancel"), func(): cancelled = true))


func _show_report(r: Dictionary) -> void:
	progress.value = 100.0 if r["ok"] else progress.value
	title_label.text = tr("Video ready") if r["ok"] else tr("Export failed")
	if r["ok"]:
		var where: String = r.get("gallery_file", "")
		status_label.text = tr("Saved to %s") % (where if where != "" else r["file"])
	else:
		status_label.text = r["error"]
	var enc: Dictionary = r["encoder"]
	var lines := [
		tr("%.1f s of video in %.1f s  (%.2fx real time)") % [r["video_seconds"], r["wall_seconds"], r["realtime_factor"]],
		tr("per frame: %.1f ms  (logic %.1f · render %.1f · encode %.1f)") % [
			r["ms_per_frame"], r["update_ms"], r["render_ms"], r["encode_ms"]],
		tr("encoder: %s %s  ·  %.1f MB") % [r["backend"], enc.get("codec", ""), r["file_bytes"] / 1048576.0],
		_audio_line(r),
		"%s  ·  %s" % [r["device"]["model"], r["device"]["gpu"]],
	]
	stats_label.text = "\n".join(lines)
	stats_label.visible = true

	for c in buttons.get_children():
		c.queue_free()
	buttons.add_child(_button(tr("Back"), func(): get_tree().change_scene_to_file(
			"res://scenes/menu.tscn" if benchmark else "res://scenes/match.tscn")))
	buttons.add_child(_button(tr("Again"), func(): _restart(input_mode)))
	if backend == Backend.NATIVE_SURFACE:
		buttons.add_child(_button(tr("Try CPU path"), func(): _restart(2)))


func _audio_line(r: Dictionary) -> String:
	var a: Dictionary = r.get("audio", {})
	var enc: Dictionary = r["encoder"]
	if not a.get("ok", false):
		return tr("audio: none (%s)") % a.get("error", "?")
	if String(enc.get("audio_error", "")) != "":
		return tr("audio: mixed but not encoded (%s)") % enc["audio_error"]
	return tr("audio: AAC %d kbps  ·  %.1f LUFS  ·  mixed in %d ms") % [AUDIO_BITRATE / 1000, a.get("lufs", 0.0), int(a.get("mix_ms", 0))]


func _restart(mode: int) -> void:
	Game.export_benchmark = benchmark
	Game.export_input = mode
	Game.config = cfg
	get_tree().reload_current_scene()


func _fail(msg: String) -> void:
	finished.emit({"ok": false, "error": msg})
	title_label.text = tr("Export failed")
	status_label.text = msg
	for c in buttons.get_children():
		c.queue_free()
	buttons.add_child(_button(tr("Back"), func(): get_tree().change_scene_to_file("res://scenes/menu.tscn")))
	if Game.quit_after_export:
		print("EXPORT_RESULT ", JSON.stringify({"ok": false, "error": msg}))
		get_tree().quit(1)


func _label(text: String, size_px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ls := LabelSettings.new()
	ls.font_size = size_px
	ls.font_color = color
	l.label_settings = ls
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 36)
	b.pressed.connect(cb)
	return b
