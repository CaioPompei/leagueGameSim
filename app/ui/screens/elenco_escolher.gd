extends Screen
## Studio, step 1 (Elenco): who competes. Opens with the draft roster (6 most used). The picked
## ones sit in a tray at the top with a ✕ each; tapping a card toggles it (picked = Gema clara + ✓).
## Long-press on a card edits it, and the edit button on each card does the same.

const MIN_PICK := 2
const MAX_PICK := 8   # what the sim takes per match

var _only_favorites := false
var _tray: HBoxContainer
var _count: Label
var _grid: GridContainer
var _next: Button


func build() -> void:
	set_top("Novo episódio", "close", [UI.mode_badge("studio")])
	set_steps(1)
	var head := UI.hbox(10)
	var t := UI.title("Quem vai competir?", 24)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var pill := PanelContainer.new()
	var psb := RB.flat(RB.BRANCO, 999)
	psb.border_color = RB.INK
	psb.set_border_width_all(RB.pxi(2))
	RB.with_margins(psb, 10, 3)
	pill.add_theme_stylebox_override("panel", psb)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count = UI.label("", 14, 900, RB.INK, false)
	pill.add_child(_count)
	head.add_child(pill)
	body.add_child(head)

	var tray_scroll := ScrollContainer.new()
	tray_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tray_scroll.custom_minimum_size.y = RB.px(80)
	_tray = UI.hbox(2)
	tray_scroll.add_child(_tray)
	body.add_child(tray_scroll)

	var chips := UI.chip_flow(8)
	var rnd := UI.button("Aleatório", "Chip", "shuffle")
	rnd.pressed.connect(_random)
	chips.add_child(rnd)
	var new_b := UI.button("Criar novo", "Chip", "plus")
	new_b.pressed.connect(func(): Nav.go("elenco_editar", {"id": "", "tab": "aparencia"}))
	chips.add_child(new_b)
	var fav := UI.button("Favoritos", "Chip", "star")
	fav.toggle_mode = true
	fav.button_pressed = _only_favorites
	fav.toggled.connect(func(on):
		_only_favorites = on
		_refresh())
	chips.add_child(fav)
	for ch in chips.get_children():
		ch.add_theme_constant_override("h_separation", RB.pxi(5))
		ch.add_theme_font_size_override("font_size", RB.pxi(13.5))
		var sb := RB.with_margins(RB.box(RB.BRANCO, 999.0, 2.0, 0.0), 11, 8)
		ch.add_theme_stylebox_override("normal", sb)
		ch.add_theme_stylebox_override("hover", sb)
		var on := RB.with_margins(RB.box(RB.GEMA_CLARA, 999.0, 2.0, 0.0), 11, 8)
		ch.add_theme_stylebox_override("pressed", on)
		ch.add_theme_stylebox_override("hover_pressed", on)
	body.add_child(chips)

	_grid = GridContainer.new()
	_grid.columns = 3
	_grid.add_theme_constant_override("h_separation", RB.pxi(10))
	_grid.add_theme_constant_override("v_separation", RB.pxi(12))
	body.add_child(_grid)

	_next = UI.primary("Próximo: Modo", func(): Nav.go("modo_escolher"))
	_refresh()


func _roster() -> Array:
	return Flow.draft.get("roster", [])


func _refresh() -> void:
	var roster := _roster()
	# drop ids that no longer exist (deleted competitors)
	var valid := roster.filter(func(id): return not Repo.competitor(str(id)).is_empty())
	if valid.size() != roster.size():
		Flow.draft["roster"] = valid
		roster = valid
	var all := Repo.competitors()
	_count.text = "%d de %d" % [roster.size(), all.size()]
	for c in _tray.get_children():
		c.queue_free()
	for id in roster:
		_tray.add_child(_tray_item(Repo.competitor(str(id))))
	if roster.is_empty():
		_tray.add_child(UI.label("Toque nos competidores abaixo para escalar.", 14, 700, RB.LILAS, false))
	for c in _grid.get_children():
		c.queue_free()
	for c in all:
		if _only_favorites and not c.get("favorite", false) and not c["id"] in roster:
			continue
		_grid.add_child(_card(c, c["id"] in roster))
	var enough := roster.size() >= MIN_PICK
	_next.disabled = not enough
	var hint := "Rascunho salvo automaticamente" if enough else "Escolha pelo menos %d competidores para seguir" % MIN_PICK
	if _next.get_parent():
		_next.get_parent().remove_child(_next)
	set_bottom([_next], hint)


func _tray_item(c: Dictionary) -> Control:
	var v := UI.vbox(0)
	v.custom_minimum_size.x = RB.px(60)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(RB.px(60), RB.px(54))
	var a := Avatar.make(c, 42)
	a.position = Vector2(RB.px(6), RB.px(10))
	a.size = Vector2(RB.px(42), RB.px(42))
	holder.add_child(a)
	# ✕ of 28 px drawn inside a 44 px target
	var x := Button.new()
	x.flat = true
	x.tooltip_text = "Tirar %s do elenco" % c["name"]
	x.custom_minimum_size = Vector2(RB.px(44), RB.px(44))
	x.size = x.custom_minimum_size
	x.position = Vector2(RB.px(24), RB.px(-6))
	x.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		x.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var dot := PanelContainer.new()
	var dsb := RB.flat(RB.BRANCO, 999)
	dsb.border_color = RB.INK
	dsb.set_border_width_all(RB.pxi(2))
	dot.add_theme_stylebox_override("panel", dsb)
	dot.custom_minimum_size = Vector2(RB.px(28), RB.px(28))
	dot.position = Vector2(RB.px(8), RB.px(8))
	dot.size = dot.custom_minimum_size
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.add_child(UI.icon("close", 14, RB.INK))
	x.add_child(dot)
	x.pressed.connect(_toggle.bind(c["id"]))
	holder.add_child(x)
	v.add_child(holder)
	var n := UI.label(c["name"], 13, 800, RB.INK, false)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	n.custom_minimum_size.x = RB.px(60)
	v.add_child(n)
	return v


func _card(c: Dictionary, picked: bool) -> Control:
	var content := UI.vbox(6)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	var a := Avatar.make(c, 52, "alegria" if picked else "neutro")
	a.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(a)
	var n := UI.label(c["name"], 14, 900)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.max_lines_visible = 2
	content.add_child(n)
	var tip := "%s %s" % ["Tirar" if picked else "Escalar", c["name"]]
	var card := UI.tap_card(content, RB.GEMA_CLARA if picked else RB.BRANCO, Callable(), tip, 18, 4, 10)
	card.custom_minimum_size.y = RB.px(112)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var btn: Button = card.get_meta("button")
	_wire_card(btn, c["id"])

	var wrap := MarginContainer.new()
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.add_child(card)
	var over := Control.new()
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(over)
	var edit := Button.new()
	edit.flat = true
	edit.tooltip_text = "Editar %s" % c["name"]
	edit.icon = Icons.get_icon("wand", 16, RB.LILAS, 2.6)
	edit.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.custom_minimum_size = Vector2(RB.px(44), RB.px(44))
	edit.size = edit.custom_minimum_size
	edit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		edit.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	edit.pressed.connect(_edit.bind(c["id"]))
	over.add_child(edit)
	if picked:
		var badge := PanelContainer.new()
		var bsb := RB.flat(RB.FOLHA, 999)
		bsb.border_color = RB.INK
		bsb.set_border_width_all(RB.pxi(2.5))
		badge.add_theme_stylebox_override("panel", bsb)
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(UI.icon("check", 16, RB.INK))
		badge.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_left = -RB.px(34)
		badge.offset_right = -RB.px(6)
		badge.offset_top = RB.px(6)
		badge.offset_bottom = RB.px(34)
		over.add_child(badge)
	return wrap


## Tap toggles; holding for half a second opens the editor instead.
func _wire_card(btn: Button, id: String) -> void:
	var state := {"timer": null, "fired": false}
	btn.button_down.connect(func():
		state["fired"] = false
		var timer := get_tree().create_timer(0.5)
		state["timer"] = timer
		timer.timeout.connect(func():
			if state["timer"] == timer and btn.is_pressed():
				state["fired"] = true
				_edit(id)))
	btn.button_up.connect(func(): state["timer"] = null)
	btn.pressed.connect(func():
		if not state["fired"]:
			_toggle(id))


func _toggle(id: String) -> void:
	var roster := _roster()
	if id in roster:
		roster.erase(id)
	elif roster.size() >= MAX_PICK:
		toast("Cabem até %d por partida. Tire alguém antes." % MAX_PICK)
		return
	else:
		roster.append(id)
	Flow.draft["roster"] = roster
	_refresh()


func _edit(id: String) -> void:
	Nav.go("elenco_editar", {"id": id, "tab": "aparencia"})


func _random() -> void:
	var before := _roster().duplicate()
	var pool := Repo.competitors()
	pool.shuffle()
	var n := clampi(before.size(), MIN_PICK, MAX_PICK) if before.size() >= MIN_PICK else 6
	var out := []
	for c in pool.slice(0, mini(n, pool.size())):
		out.append(c["id"])
	Flow.draft["roster"] = out
	_refresh()
	toast("Elenco sorteado", "Desfazer", func():
		Flow.draft["roster"] = before
		_refresh())
