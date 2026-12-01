class_name UI
extends RefCounted
## Factories for the Rebuliço components (caderno "Kit de componentes"). Every size is in mockup
## px. Rules the factories keep: one primary per screen, targets >= 44 px (primary 56), text
## >= 13 px, icon buttons always carry a tooltip that names the action.


static func label(text: String, size := 15.0, weight := 800, color := RB.INK, wrap := true) -> Label:
	var l := Label.new()
	l.text = text
	var ls := LabelSettings.new()
	ls.font = RB.text_font(weight)
	ls.font_size = RB.pxi(size)
	ls.font_color = color
	l.label_settings = ls
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = RB.px(40)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Lilita One title. outline > 0 draws the sticker outline used on the logo and match banners.
static func title(text: String, size := 24.0, color := RB.INK, outline := 0.0, outline_color := RB.INK) -> Label:
	var l := Label.new()
	l.text = text
	var ls := LabelSettings.new()
	ls.font = RB.display_font()
	ls.font_size = RB.pxi(size)
	ls.font_color = color
	ls.line_spacing = -RB.px(size * 0.12)
	if outline > 0.0:
		ls.outline_size = RB.pxi(outline)
		ls.outline_color = outline_color
	l.label_settings = ls
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = RB.px(40)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## variant: "Primary" (tomato, 56 px), "" (secondary, white outlined, 52 px), "Chip" (40 px),
## "TextLink" (dark tomato text), "Ghost" (bare).
static func button(text: String, variant := "", icon := "", height := -1.0) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = variant
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var h := height
	if h < 0:
		h = {"Primary": 56.0, "Chip": 40.0, "TextLink": 44.0, "Ghost": 44.0}.get(variant, 52.0)
	b.custom_minimum_size.y = RB.px(h)
	if icon != "":
		var col := RB.TOMATE_ESC if variant == "TextLink" else RB.INK
		b.icon = Icons.get_icon(icon, 16.0 if variant == "Chip" else 20.0, col, 2.6)
	if variant == "Primary" or variant == "":
		b.add_theme_font_override("font", RB.text_font(900))
	return b


static func primary(text: String, cb: Callable, icon := "") -> Button:
	var b := button(text, "Primary", icon)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	return b


static func secondary(text: String, cb: Callable, icon := "") -> Button:
	var b := button(text, "", icon)
	b.pressed.connect(cb)
	return b


## Round icon-only button. tip is the action in words (tooltip + accessibility name).
static func icon_button(icon: String, tip: String, cb: Callable, bg := RB.BRANCO, diameter := 44.0, ink := RB.INK) -> Button:
	var b := Button.new()
	b.icon = Icons.get_icon(icon, diameter * 0.5, ink, 2.6)
	b.tooltip_text = tip
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(RB.px(diameter), RB.px(diameter))
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var n := RB.box(bg, 999, 2.5, 3.0)
	var p := RB.box(bg.darkened(0.06), 999, 2.5, 0.0)
	p.content_margin_top = RB.px(3)
	for st in ["normal", "hover"]:
		b.add_theme_stylebox_override(st, n)
	b.add_theme_stylebox_override("pressed", p)
	b.add_theme_stylebox_override("hover_pressed", p)
	b.add_theme_stylebox_override("disabled", RB.box(RB.ALGODAO, 999, 2.5, 0.0, RB.OFF))
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if cb.is_valid():
		b.pressed.connect(cb)
	return b


## "Studio" (tomato) or "Simulação" (sky) badge shown at the top of every screen of each mode.
static func mode_badge(kind: String) -> Control:
	var studio := kind == "studio"
	var p := PanelContainer.new()
	var sb := RB.box(RB.TOMATE if studio else RB.CEU, 999, 2.0, 0.0)
	RB.with_margins(sb, 12, 5)
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", RB.pxi(6))
	var ic := TextureRect.new()
	ic.texture = Icons.get_icon("film" if studio else "eye", 15, RB.INK, 2.6)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(ic)
	h.add_child(label("Studio" if studio else "Simulação", 14, 900, RB.INK, false))
	p.add_child(h)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


const STEPS := ["Elenco", "Modo", "Arena", "Vídeo"]

## Studio step bar. current is 1..4; steps before it show as done unless done_upto says
## otherwise. Tapping a done step calls on_tap(step).
static func step_bar(current: int, on_tap: Callable, done_upto := -1) -> Control:
	var done := current - 1 if done_upto < 0 else done_upto
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	for i in 4:
		var n := i + 1
		var state := "done" if n <= done and n != current else ("current" if n == current else "pending")
		var b := Button.new()
		b.theme_type_variation = "Ghost"
		b.flat = true
		b.custom_minimum_size = Vector2(RB.px(64), RB.px(52))
		b.tooltip_text = "Etapa %d, %s%s" % [n, STEPS[i], " (feita, toque para voltar)" if state == "done" else ""]
		b.disabled = state != "done"
		b.focus_mode = Control.FOCUS_ALL if state == "done" else Control.FOCUS_NONE
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", RB.pxi(2))
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var dot := Widgets.StepDot.new()
		dot.number = n
		dot.state = state
		dot.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(dot)
		var l := label(STEPS[i], 13, 900 if state != "pending" else 700, RB.INK if state != "pending" else RB.LILAS, false)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		b.add_child(v)
		if state == "done" and on_tap.is_valid():
			b.pressed.connect(on_tap.bind(n))
		h.add_child(b)
		if i < 3:
			var line := ColorRect.new()
			line.color = RB.FOLHA if n <= done and n + 1 <= maxi(done, current) else RB.LINHA
			line.custom_minimum_size = Vector2(RB.px(18), RB.px(3))
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var wrap := MarginContainer.new()
			wrap.add_theme_constant_override("margin_top", RB.pxi(13))
			wrap.add_theme_constant_override("margin_left", RB.pxi(4))
			wrap.add_theme_constant_override("margin_right", RB.pxi(4))
			wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			wrap.add_child(line)
			wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_child(wrap)
	return h


## Segmented control on a sand track. Returns the container; selection calls on_change(index).
static func segmented(labels: Array, selected: int, on_change: Callable, height := 44.0) -> Control:
	var p := PanelContainer.new()
	var sb := RB.flat(RB.AREIA, 999)
	RB.with_margins(sb, 4, 4)
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", RB.pxi(4))
	var group := ButtonGroup.new()
	var on_sb := RB.with_margins(RB.box(RB.BRANCO, 999, 2.5, 2.0), 8, 0)
	var off_sb := RB.with_margins(StyleBoxEmpty.new(), 8, 0)
	for i in labels.size():
		var b := Button.new()
		b.text = str(labels[i])
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == selected
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = RB.px(height - 8)
		b.add_theme_font_size_override("font_size", RB.pxi(14))
		b.add_theme_font_override("font", RB.text_font(800))
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for st in ["normal", "hover", "disabled"]:
			b.add_theme_stylebox_override(st, off_sb)
		b.add_theme_stylebox_override("pressed", on_sb)
		b.add_theme_stylebox_override("hover_pressed", on_sb)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", RB.LILAS)
		b.add_theme_color_override("font_hover_color", RB.INK)
		b.add_theme_color_override("font_pressed_color", RB.INK)
		b.add_theme_color_override("font_hover_pressed_color", RB.INK)
		b.pressed.connect(func(): on_change.call(i))
		h.add_child(b)
	p.add_child(h)
	return p


## Label + value in words on top, slider below, low/high words under it.
## words: Callable(value 0..1) -> String.
static func slider_row(text: String, value: float, low: String, high: String, words: Callable, on_change: Callable) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", RB.pxi(2))
	var top := HBoxContainer.new()
	var name_l := label(text, 15, 800, RB.INK, false)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(name_l)
	var val_l := label(words.call(value), 15, 900, RB.INK, false)
	top.add_child(val_l)
	v.add_child(top)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.01
	s.value = value
	s.custom_minimum_size.y = RB.px(36)
	s.tooltip_text = text
	s.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	s.value_changed.connect(func(x):
		val_l.text = words.call(x)
		on_change.call(x))
	v.add_child(s)
	if low != "" or high != "":
		var ends := HBoxContainer.new()
		var lo := label(low, 13, 700, RB.LILAS, false)
		lo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ends.add_child(lo)
		ends.add_child(label(high, 13, 700, RB.LILAS, false))
		v.add_child(ends)
	return v


static func switch(on: bool, on_change: Callable, tip := "") -> Widgets.Switch:
	var sw := Widgets.Switch.new()
	sw.button_pressed = on
	sw.tooltip_text = tip
	sw.toggled.connect(on_change)
	return sw


## Label (+ description) on the left, switch on the right. The whole row is the target.
static func toggle_row(text: String, desc: String, on: bool, on_change: Callable, locked := false, lock_reason := "") -> Control:
	var h := HBoxContainer.new()
	h.custom_minimum_size.y = RB.px(52)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 0)
	v.add_child(label(text, 15, 800, RB.LILAS if locked else RB.INK))
	if desc != "":
		v.add_child(label(desc, 13, 700, RB.LILAS))
	h.add_child(v)
	var sw := switch(on, on_change, text if not locked else "%s: %s" % [text, lock_reason])
	sw.locked = locked
	sw.disabled = locked
	sw.custom_minimum_size.x = RB.px(86 if locked else 60)
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(sw)
	return h


static func stepper_row(text: String, value: int, mn: int, mx: int, on_change: Callable) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", RB.pxi(10))
	var l := label(text, 15, 800)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var val := label(str(value), 18, 900, RB.INK, false)
	val.custom_minimum_size.x = RB.px(40)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var state := {"v": value}
	var minus := icon_button("minus", "Diminuir %s" % text.to_lower(), Callable())
	var plus := icon_button("plus", "Aumentar %s" % text.to_lower(), Callable())
	var refresh := func():
		val.text = str(state["v"])
		minus.disabled = state["v"] <= mn
		plus.disabled = state["v"] >= mx
	minus.pressed.connect(func():
		state["v"] = maxi(mn, state["v"] - 1)
		refresh.call()
		on_change.call(state["v"]))
	plus.pressed.connect(func():
		state["v"] = mini(mx, state["v"] + 1)
		refresh.call()
		on_change.call(state["v"]))
	refresh.call()
	h.add_child(minus)
	h.add_child(val)
	h.add_child(plus)
	return h


static func card(content: Control, selected := false, pad := 14.0) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := RB.box(RB.GEMA_CLARA if selected else RB.BRANCO, 18, 3, 4)
	RB.with_margins(sb, pad, pad)
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(content)
	return p


static func sand(content: Control, pad := 14.0) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", RB.with_margins(RB.flat(RB.AREIA, 16), pad, pad * 0.85))
	p.add_child(content)
	return p


## Field with label above and help (or error) below.
static func field(text: String, value: String, help := "", on_change := Callable(), max_len := 24) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", RB.pxi(4))
	v.add_child(label(text, 14, 800))
	var e := LineEdit.new()
	e.text = value
	e.max_length = max_len
	e.custom_minimum_size.y = RB.px(48)
	e.add_theme_font_override("font", RB.text_font(800))
	e.tooltip_text = text
	if on_change.is_valid():
		e.text_changed.connect(on_change)
	v.add_child(e)
	if help != "":
		v.add_child(label(help, 13, 700, RB.LILAS))
	return v


static func spacer(h := 8.0, w := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(RB.px(w), RB.px(h))
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func hbox(sep := 10.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", RB.pxi(sep))
	return h


static func vbox(sep := 10.0) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", RB.pxi(sep))
	return v


static func icon(name: String, size := 22.0, color := RB.INK) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Icons.get_icon(name, size, color)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return t


## Flow container of chips that wrap onto new lines.
static func chip_flow(sep := 8.0) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", RB.pxi(sep))
	f.add_theme_constant_override("v_separation", RB.pxi(sep))
	return f


## Small read-only chip ("Corrida", "Último de Pé"). on = green check.
static func tag(text: String, on := true, faded := false) -> Control:
	var p := PanelContainer.new()
	var sb := RB.flat(RB.MENTA if on else RB.BRANCO, 999)
	sb.border_color = RB.LILAS if faded else RB.INK
	sb.set_border_width_all(RB.pxi(2))
	RB.with_margins(sb, 8, 2)
	p.add_theme_stylebox_override("panel", sb)
	var h := hbox(3)
	if on:
		h.add_child(icon("check", 12, RB.INK))
	h.add_child(label(text, 13, 800, RB.LILAS if faded else RB.INK, false))
	p.add_child(h)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


## Bottom tab bar (Início / Biblioteca / Ajustes), icon always with its word.
static func tab_bar(active: String, on_tab: Callable) -> Control:
	var p := PanelContainer.new()
	var sb := RB.flat(RB.ALGODAO)
	sb.border_color = RB.INK
	sb.border_width_top = RB.pxi(3)
	sb.content_margin_top = RB.px(8)
	sb.content_margin_bottom = RB.px(10)
	p.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	for t in [["inicio", "Início", "home"], ["biblioteca", "Biblioteca", "grid"], ["ajustes", "Ajustes", "gear"]]:
		var on: bool = t[0] == active
		var b := Button.new()
		b.theme_type_variation = "Ghost"
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = RB.px(56)
		b.tooltip_text = t[1]
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", RB.pxi(2))
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pill := PanelContainer.new()
		var psb := RB.flat(RB.GEMA_CLARA if on else Color.TRANSPARENT, 999)
		if on:
			psb.border_color = RB.INK
			psb.set_border_width_all(RB.pxi(2))
		RB.with_margins(psb, 18, 3)
		pill.add_theme_stylebox_override("panel", psb)
		pill.add_child(icon(t[2], 20, RB.INK if on else RB.LILAS))
		pill.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(pill)
		var l := label(t[1], 13, 900 if on else 700, RB.INK if on else RB.LILAS, false)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		b.add_child(v)
		b.pressed.connect(on_tab.bind(t[0]))
		h.add_child(b)
	p.add_child(h)
	return p


## Avatar row (roster preview). crossed: ids drawn with a red X.
static func avatar_row(roster: Array, size := 36.0, sep := 8.0) -> HBoxContainer:
	var h := hbox(sep)
	for id in roster:
		var c := Repo.competitor(str(id))
		if c.is_empty():
			continue
		var a := Avatar.make(c, size)
		a.tooltip_text = c["name"]
		h.add_child(a)
	return h


## Card that is one big button: the panel sizes itself to its content (so wrapped text works)
## and a transparent Button laid over it takes the tap. The panel sinks while pressed.
static func tap_card(content: Control, bg: Color, cb: Callable, tip := "", radius := 18.0, shadow := 4.0, pad := 14.0, border := 3.0) -> PanelContainer:
	var p := PanelContainer.new()
	var n := RB.with_margins(RB.box(bg, radius, border, shadow), pad, pad)
	var dn := RB.with_margins(RB.box(bg.darkened(0.05), radius, border, 0.0), pad, pad)
	dn.content_margin_top = RB.px(pad + shadow)
	p.add_theme_stylebox_override("panel", n)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ignore_mouse(content)
	p.add_child(content)
	var b := Button.new()
	b.flat = true
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var focus := RB.flat(Color.TRANSPARENT, radius)
	focus.draw_center = false
	focus.border_color = RB.CEU
	focus.set_border_width_all(RB.pxi(3))
	b.add_theme_stylebox_override("focus", focus)
	b.button_down.connect(func(): p.add_theme_stylebox_override("panel", dn))
	b.button_up.connect(func(): p.add_theme_stylebox_override("panel", n))
	if cb.is_valid():
		b.pressed.connect(cb)
	p.add_child(b)
	# Behind the content: taps on text/art fall through to it, real buttons inside keep theirs.
	p.move_child(b, 0)
	# PanelContainer fits every child to its content rect; the button must cover the border too.
	p.sort_children.connect(func():
		b.position = Vector2.ZERO
		b.size = p.size)
	p.set_meta("button", b)
	return p


## Lets taps through to the card's button (interactive children opt back in themselves).
static func _ignore_mouse(c: Control) -> void:
	for ch in c.get_children():
		if ch is Control and not (ch is BaseButton or ch is Slider or ch is LineEdit or ch is ScrollContainer):
			ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_ignore_mouse(ch)


## Big entry card of Início / Boas-vindas: coloured, icon in a cream circle, title, one line and a
## chevron. extra: optional control under the text (step chips).
static func door_card(title_text: String, desc: String, icon_name: String, bg: Color, cb: Callable, extra: Control = null) -> PanelContainer:
	var v := vbox(8)
	var h := hbox(12)
	var circle := PanelContainer.new()
	var csb := RB.flat(RB.ALGODAO, 999)
	csb.border_color = RB.INK
	csb.set_border_width_all(RB.pxi(3))
	circle.add_theme_stylebox_override("panel", csb)
	circle.custom_minimum_size = Vector2(RB.px(52), RB.px(52))
	circle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	circle.add_child(icon(icon_name, 26, RB.INK))
	h.add_child(circle)
	var tv := vbox(4)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(title(title_text, 26))
	tv.add_child(label(desc, 14, 800))
	h.add_child(tv)
	h.add_child(icon("chev", 24, RB.INK))
	v.add_child(h)
	if extra:
		v.add_child(extra)
	return tap_card(v, bg, cb, title_text, 24, 6, 16)


## Little outlined pills ("1 Elenco", "2 Modo"...).
static func pills(items: Array) -> HFlowContainer:
	var f := chip_flow(6)
	f.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for it in items:
		var p := PanelContainer.new()
		var sb := RB.flat(RB.ALGODAO, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2))
		RB.with_margins(sb, 8, 2)
		p.add_theme_stylebox_override("panel", sb)
		p.add_child(label(str(it), 13, 900, RB.INK, false))
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		f.add_child(p)
	return f
