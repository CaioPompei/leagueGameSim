class_name MatchPreview
extends PanelContainer
## The video as it will be exported (1080x1920 match render) inside a phone-shaped frame, with
## play/pause, speed and seeking. The sim is deterministic, so seeking replays from the start up
## to the target tick; the timeline (length, eliminations, finishes) is measured once with a
## headless run.

signal ended
signal ticked(seconds: float)

const MatchScript := preload("res://scripts/match.gd")

var cfg: Dictionary
var viewport: SubViewport
var match_node: Control
var tex: TextureRect
var total_seconds := 1.0
var markers: Array = []   # [{t, kind}] kind: "out" (eliminated) | "finish"
var _ended := false


func _init() -> void:
	var sb := RB.box(RB.INK, 22, 3, 4)
	RB.with_margins(sb, 6, 6)
	sb.content_margin_bottom = RB.px(10)
	add_theme_stylebox_override("panel", sb)
	clip_contents = true


func setup(config: Dictionary) -> void:
	cfg = config
	if viewport:
		viewport.queue_free()
	viewport = SubViewport.new()
	viewport.size = Vector2i(1080, 1920)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	match_node = MatchScript.new()
	match_node.cfg = cfg
	match_node.embedded = true
	match_node.size = Vector2(1080, 1920)
	match_node.finished.connect(func(_r):
		_ended = true
		ended.emit())
	viewport.add_child(match_node)
	if tex == null:
		tex = TextureRect.new()
		tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(tex)
	tex.texture = viewport.get_texture()
	_measure()


func _measure() -> void:
	markers.clear()
	var sim = Game.new_sim()
	if sim == null or not sim.setup(cfg):
		return
	var guard := 0
	while not sim.is_done() and guard < 60 * 300:
		sim.step(60)
		guard += 60
	total_seconds = maxf(1.0, float(sim.get_tick()) / SimC.TICKS_PER_SECOND)
	for e in sim.get_events_since(0):
		var t := int(e["type"])
		if t == SimC.Ev.ELIMINATED or t == SimC.Ev.FROZEN:
			markers.append({"t": float(e["tick"]) / SimC.TICKS_PER_SECOND, "kind": "out"})
		elif t == SimC.Ev.FINISHED and int(e.get("extra", 0)) <= 3:
			markers.append({"t": float(e["tick"]) / SimC.TICKS_PER_SECOND, "kind": "finish"})


func seconds() -> float:
	if match_node == null or match_node.sim == null:
		return 0.0
	return float(match_node.sim.get_tick()) / SimC.TICKS_PER_SECOND


func is_playing() -> bool:
	return match_node != null and not match_node.paused


func set_playing(on: bool) -> void:
	if match_node:
		match_node.paused = not on
		if on and _ended:
			seek(0.0)


func set_speed(s: float) -> void:
	if match_node:
		match_node.speed = s


func seek(t: float) -> void:
	if match_node == null or match_node.sim == null:
		return
	var target := int(clampf(t, 0.0, total_seconds) * SimC.TICKS_PER_SECOND)
	var keep_paused: bool = match_node.paused
	match_node._start()
	_ended = false
	var sim = match_node.sim
	while sim.get_tick() < target and not sim.is_done():
		sim.step(1)
		if sim.get_tick() % 6 == 0:
			match_node._process_events()
	match_node._process_events()
	match_node.view.prev = PackedFloat32Array()
	match_node.view.curr = sim.get_competitor_states()
	match_node.view.texts.clear()
	match_node.view.bubbles.clear()
	match_node.paused = keep_paused
	match_node._advance(0.0)


func _process(_delta: float) -> void:
	if match_node and match_node.sim:
		ticked.emit(seconds())
