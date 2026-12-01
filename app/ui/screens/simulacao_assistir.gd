extends Screen
## Simulação, watching: full screen, four big controls with text (Pausar, 2x, Ir ao fim, Outra)
## that hide after 3 s and come back with a tap. No steps, no fields.

const MatchScript := preload("res://scripts/match.gd")
const HIDE_AFTER := 3.0

var match_node: Control
var _controls: Control
var _top: Control
var _pause_btn: Button
var _speed_btn: Button
var _progress: Widgets.Bar
var _time_l: Label
var _end_l: Label
var _info_l: Label
var _idle := 0.0
var _cfg: Dictionary


func background() -> Color:
	return RB.INK


func build() -> void:
	scroll.visible = false
	header.visible = false
	_cfg = Flow.config()
	match_node = MatchScript.new()
	match_node.cfg = _cfg
	match_node.embedded = true
	match_node.top_inset = RB.px(_safe_top() + 50)
	match_node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	match_node.finished.connect(_on_finished)
	add_child(match_node)
	move_child(match_node, 1)

	_top = UI.hbox(10)
	_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_top.offset_left = RB.px(16)
	_top.offset_right = -RB.px(16)
	_top.offset_top = RB.px(_safe_top() + 8)
	_top.add_child(UI.icon_button("close", "Fechar a partida", func(): Nav.back()))
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top.add_child(fill)
	_top.add_child(UI.mode_badge("sim"))
	add_child(_top)

	_controls = UI.vbox(10)
	_controls.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_controls.offset_left = RB.px(16)
	_controls.offset_right = -RB.px(16)
	_controls.offset_bottom = -RB.px(20)
	_controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", RB.with_margins(RB.flat(Color(RB.INK, 0.86), 20), 12, 12))
	var inner := UI.vbox(8)
	_progress = Widgets.Bar.new()
	_progress.height_px = 8
	_progress.custom_minimum_size.y = RB.px(10)
	_progress.color = RB.CEU
	_progress.track = Color(1, 1, 1, 0.25)
	_progress.outline = false
	inner.add_child(_progress)
	var times := UI.hbox(8)
	_time_l = UI.label("0:00", 13, 800, RB.ALGODAO, false)
	times.add_child(_time_l)
	_info_l = UI.label("", 13, 800, RB.ALGODAO, false)
	_info_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_info_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	times.add_child(_info_l)
	_end_l = UI.label("", 13, 800, RB.ALGODAO, false)
	times.add_child(_end_l)
	inner.add_child(times)
	var row := UI.hbox(10)
	_pause_btn = _tile("Pausar", "pause", _toggle_pause, true)
	row.add_child(_pause_btn)
	_speed_btn = _tile("2×", "fwd", _toggle_speed)
	row.add_child(_speed_btn)
	row.add_child(_tile("Ir ao fim", "bolt", func(): match_node.skip_to_end()))
	row.add_child(_tile("Outra", "shuffle", _another))
	inner.add_child(row)
	bg.add_child(inner)
	_controls.add_child(bg)
	add_child(_controls)


func _tile(text: String, icon_name: String, cb: Callable, yellow := false) -> Button:
	var b := Button.new()
	b.text = text
	b.icon = Icons.get_icon(icon_name, 24, RB.INK, 2.8)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = RB.px(64)
	b.add_theme_font_override("font", RB.text_font(900))
	b.add_theme_font_size_override("font_size", RB.pxi(13))
	var bgc := RB.GEMA if yellow else RB.BRANCO
	var n := RB.with_margins(RB.box(bgc, 16, 2.5, 3), 4, 6)
	var p := RB.with_margins(RB.box(bgc.darkened(0.06), 16, 2.5, 0), 4, 6)
	p.content_margin_top = RB.px(9)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", n)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("hover_pressed", p)
	b.pressed.connect(func():
		_idle = 0.0
		cb.call())
	return b


func _process(delta: float) -> void:
	if match_node == null or match_node.sim == null:
		return
	_idle += delta
	var show: bool = _idle < HIDE_AFTER or match_node.paused
	_controls.modulate.a = move_toward(_controls.modulate.a, 1.0 if show else 0.0, delta * 4.0)
	_top.modulate.a = _controls.modulate.a
	_controls.visible = _controls.modulate.a > 0.01
	_top.visible = _controls.visible
	var sim = match_node.sim
	var t := float(sim.get_tick()) / SimC.TICKS_PER_SECOND
	var total := float(_cfg["mode"].get("max_seconds", 60.0)) + 2.0
	_progress.set_value(clampf(t / total, 0.0, 1.0))
	_time_l.text = _mmss(t)
	_end_l.text = _mmss(total)
	var alive := 0
	var st: PackedFloat32Array = sim.get_competitor_states()
	for i in range(st.size() / SimC.STRIDE):
		if int(st[i * SimC.STRIDE + SimC.F_STATUS]) == SimC.Status.ACTIVE:
			alive += 1
	_info_l.text = "Partida nº %d · %d de %d em jogo" % [int(_cfg["seed"]), alive, st.size() / SimC.STRIDE]


func _gui_input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		_idle = 0.0


func _input(event: InputEvent) -> void:
	if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
		_idle = 0.0


func _toggle_pause() -> void:
	match_node.paused = not match_node.paused
	_pause_btn.text = "Continuar" if match_node.paused else "Pausar"
	_pause_btn.icon = Icons.get_icon("play" if match_node.paused else "pause", 24, RB.INK, 2.8)


func _toggle_speed() -> void:
	match_node.speed = 1.0 if match_node.speed > 1.0 else 2.0
	_speed_btn.text = "1×" if match_node.speed > 1.0 else "2×"


func _another() -> void:
	var mode_id: String = Flow.draft["mode_id"]
	Flow.suggest_sim(mode_id)
	Nav.replace("simulacao_assistir")


func _on_finished(ranking: PackedInt32Array) -> void:
	var ids := []
	for idx in ranking:
		ids.append(_cfg["competitors"][idx]["id"])
	var sim = match_node.sim
	await get_tree().create_timer(0.6).timeout
	if Nav.current != self:
		return
	Nav.replace("simulacao_resultado", {
		"ranking": ids, "seconds": float(sim.get_tick()) / SimC.TICKS_PER_SECOND,
		"lead_changes": match_node.lead_changes, "excitement": int(sim.get_excitement()),
	})


static func _mmss(t: float) -> String:
	var n := int(t)
	return "%d:%02d" % [n / 60, n % 60]


## Screenshot helper: let the match run a few seconds, then show the controls.
func shot_ready() -> void:
	await get_tree().create_timer(5.0).timeout
	_idle = 0.0
	_controls.modulate.a = 1.0
	_top.modulate.a = 1.0
	for i in 3:
		await get_tree().process_frame
