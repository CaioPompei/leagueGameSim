class_name BiblioParts
extends RefCounted
## Pieces shared by the library and the state screens (list rows, empty state, illustration tiles).


## Library row: leading art, name, one line under it and a "…" button. selected = Gema clara.
## actions: optional control shown under the row when selected.
static func row(lead: Control, name: String, sub: String, selected: bool, on_tap: Callable, on_more: Callable, actions: Control = null) -> PanelContainer:
	var v := UI.vbox(10)
	var h := UI.hbox(14)
	h.custom_minimum_size.y = RB.px(44)
	lead.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(lead)
	var tv := UI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.alignment = BoxContainer.ALIGNMENT_CENTER
	tv.add_child(UI.label(name, 16, 900))
	if sub != "":
		tv.add_child(UI.label(sub, 13, 700, RB.LILAS))
	h.add_child(tv)
	var more := UI.button("", "Ghost", "more", 44)
	more.tooltip_text = "Mais ações para %s" % name
	more.custom_minimum_size.x = RB.px(44)
	more.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	more.pressed.connect(on_more)
	h.add_child(more)
	v.add_child(h)
	if selected and actions:
		v.add_child(actions)
	var card := UI.tap_card(v, RB.GEMA_CLARA if selected else RB.BRANCO, on_tap, name, 16, 3, 12, 2.5)
	# The tap layer goes behind the content, so the buttons inside the row get their own taps.
	card.move_child(card.get_meta("button"), 0)
	return card


## Rounded square tile with an icon (and an optional round badge) for state illustrations.
static func tile(icon_name: String, bg: Color, size := 120.0, badge := "") -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(RB.px(size + 16), RB.px(size + 16))
	wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", RB.box(bg, 26, 3, 0))
	p.size = Vector2(RB.px(size), RB.px(size))
	p.position = Vector2(RB.px(8), 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(UI.icon(icon_name, size * 0.42))
	wrap.add_child(p)
	if badge != "":
		var b := PanelContainer.new()
		var sb := RB.flat(RB.BRANCO, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(3))
		b.add_theme_stylebox_override("panel", sb)
		b.size = Vector2(RB.px(48), RB.px(48))
		b.position = Vector2(RB.px(size - 24), RB.px(size - 32))
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(UI.icon(badge, 22))
		wrap.add_child(b)
	return wrap


## Empty state: big avatar on a mint circle, title, explanation, one action.
static func empty_state(title_text: String, text: String, action: String, cb: Callable) -> Control:
	var v := UI.vbox(14)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(UI.spacer(40))
	var circle := PanelContainer.new()
	var sb := RB.flat(RB.MENTA, 999)
	sb.border_color = RB.INK
	sb.set_border_width_all(RB.pxi(3))
	circle.add_theme_stylebox_override("panel", sb)
	circle.custom_minimum_size = Vector2(RB.px(184), RB.px(184))
	circle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var a := Avatar.make({"shape": "circulo", "color": "#FFC531"}, 110, "susto")
	a.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	circle.add_child(a)
	v.add_child(circle)
	v.add_child(UI.spacer(6))
	var t := UI.title(title_text, 24)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var l := UI.label(text, 15, 700, RB.LILAS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	if action != "":
		v.add_child(UI.spacer(10))
		v.add_child(UI.primary(action, cb, "plus"))
	return v


static func mmss(s) -> String:
	var n := int(s)
	return "%d:%02d" % [n / 60, n % 60]


static func mb(bytes: float) -> String:
	if bytes >= 1073741824.0:
		return ("%.1f GB" % (bytes / 1073741824.0)).replace(".", ",")
	return "%d MB" % int(round(bytes / 1048576.0))
