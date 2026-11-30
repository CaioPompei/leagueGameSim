class_name Screen
extends Control
## Base for every app screen: a top bar, an optional step bar, a scrolling body and a bottom bar
## that holds the one primary action. Screens override build() and fill `body`.

var params: Dictionary = {}
var body: VBoxContainer
var scroll: ScrollContainer
var top_bar: HBoxContainer
var header: VBoxContainer
var bottom: VBoxContainer
var _layout_root: VBoxContainer
var _toast: Control
var _bg: ColorRect

const SIDE := 16.0


func _ready() -> void:
	theme = RB.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg = ColorRect.new()
	_bg.color = background()
	_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)
	_layout_root = VBoxContainer.new()
	_layout_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layout_root.add_theme_constant_override("separation", 0)
	add_child(_layout_root)
	_layout_root.add_child(UI.spacer(_safe_top()))
	header = VBoxContainer.new()
	header.add_theme_constant_override("separation", RB.pxi(6))
	_layout_root.add_child(_pad(header, SIDE, 0))
	scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	_layout_root.add_child(scroll)
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		m.add_theme_constant_override("margin_" + side, RB.pxi(SIDE))
	m.add_theme_constant_override("margin_top", RB.pxi(6))
	m.add_theme_constant_override("margin_bottom", RB.pxi(16))
	scroll.add_child(m)
	body = VBoxContainer.new()
	body.add_theme_constant_override("separation", RB.pxi(14))
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(body)
	bottom = VBoxContainer.new()
	bottom.add_theme_constant_override("separation", 0)
	_layout_root.add_child(bottom)
	build()


func background() -> Color:
	return RB.ALGODAO


func build() -> void:
	pass


## Called by the Android back gesture / Esc. Return true when handled here.
func on_back() -> bool:
	return false


func _safe_top() -> float:
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	var inset := 0.0
	if OS.has_feature("mobile") and screen.y > 0:
		inset = float(safe.position.y) / float(screen.y) * get_viewport_rect().size.y / RB.S
	return maxf(10.0, inset)


func _pad(c: Control, h: float, v: float) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", RB.pxi(h))
	m.add_theme_constant_override("margin_right", RB.pxi(h))
	m.add_theme_constant_override("margin_top", RB.pxi(v))
	m.add_theme_constant_override("margin_bottom", RB.pxi(v))
	m.add_child(c)
	return m


## Top bar: back/close on the left, title, then any extra controls (badge, icon buttons).
## left: "back" | "close" | "" (none).
func set_top(title_text: String, left := "back", extras: Array = [], title_size := 24.0) -> Label:
	top_bar = HBoxContainer.new()
	top_bar.custom_minimum_size.y = RB.px(60)
	top_bar.add_theme_constant_override("separation", RB.pxi(10))
	if left != "":
		var tip := "Voltar" if left == "back" else "Fechar"
		top_bar.add_child(UI.icon_button(left, tip, func(): Nav.back()))
	var t := UI.title(title_text, title_size)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.autowrap_mode = TextServer.AUTOWRAP_OFF
	t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_bar.add_child(t)
	for e in extras:
		top_bar.add_child(e)
	header.add_child(top_bar)
	return t


func set_steps(current: int, done_upto := -1) -> void:
	header.add_child(UI.step_bar(current, func(step): Flow.go_step(step), done_upto))


## Bottom bar: optional hint line, then the buttons in a row (the primary one expands).
func set_bottom(buttons: Array, hint := "") -> void:
	for c in bottom.get_children():
		c.queue_free()
	var p := PanelContainer.new()
	var sb := RB.flat(background())
	sb.border_color = RB.LINHA
	sb.border_width_top = RB.pxi(2)
	RB.with_margins(sb, SIDE, 10)
	sb.content_margin_bottom = RB.px(14)
	p.add_theme_stylebox_override("panel", sb)
	var v := UI.vbox(8)
	if hint != "":
		var hl := UI.label(hint, 13, 700, RB.LILAS)
		hl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(hl)
	var row := UI.hbox(12)
	for b in buttons:
		row.add_child(b)
	v.add_child(row)
	p.add_child(v)
	bottom.add_child(p)


func set_tabs(active: String) -> void:
	bottom.add_child(UI.tab_bar(active, func(t): Nav.tab(t)))


## Dark toast at the bottom with an optional action (Desfazer). Disappears after 6 s.
func toast(text: String, action := "", cb := Callable()) -> void:
	if is_instance_valid(_toast):
		_toast.queue_free()
	var p := PanelContainer.new()
	var sb := RB.flat(RB.INK, 16)
	RB.with_margins(sb, 16, 8)
	p.add_theme_stylebox_override("panel", sb)
	var h := UI.hbox(10)
	h.custom_minimum_size.y = RB.px(44)
	var l := UI.label(text, 15, 800, RB.ALGODAO)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	if action != "":
		var b := Button.new()
		b.text = action
		b.add_theme_font_override("font", RB.text_font(900))
		b.add_theme_font_size_override("font_size", RB.pxi(15))
		b.add_theme_color_override("font_color", RB.GEMA)
		b.add_theme_color_override("font_hover_color", RB.GEMA)
		b.add_theme_color_override("font_pressed_color", RB.GEMA)
		var bsb := RB.flat(Color.TRANSPARENT, 999)
		bsb.border_color = RB.GEMA
		bsb.set_border_width_all(RB.pxi(2))
		RB.with_margins(bsb, 14, 6)
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, bsb)
		b.pressed.connect(func():
			if cb.is_valid():
				cb.call()
			p.queue_free())
		h.add_child(b)
	p.add_child(h)
	add_child(p)
	_toast = p
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	var bh := bottom.size.y
	p.offset_left = RB.px(SIDE)
	p.offset_right = -RB.px(SIDE)
	p.offset_bottom = -bh - RB.px(12)
	p.offset_top = p.offset_bottom - RB.px(60)
	p.grow_vertical = Control.GROW_DIRECTION_BEGIN
	get_tree().create_timer(6.0).timeout.connect(func():
		if is_instance_valid(p):
			p.queue_free())


## Section heading (Lilita, 20 px) with an optional link on the right.
func section(text: String, link := "", cb := Callable()) -> HBoxContainer:
	var h := UI.hbox(8)
	var t := UI.title(text, 20)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	if link != "":
		var b := UI.button(link, "TextLink")
		b.pressed.connect(cb)
		h.add_child(b)
	return h
