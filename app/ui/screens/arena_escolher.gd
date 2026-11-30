extends Screen
## Studio step 3, Arena — escolher. Filtered by the mode picked in step 2: "Arenas para Corrida
## Maluca". Chips show every mode an arena hosts. In "Ver todas" the arenas that don't fit stay
## visible, faded and dashed, with the reason in words, and can't be picked.
##
## params: all (show every arena), mode (dev/screenshots only: sets the draft mode first).

var show_all := false
var _list: VBoxContainer


func build() -> void:
	if params.has("mode"):
		Flow.set_mode(str(params["mode"]))
	show_all = str(params.get("all", "")) in ["1", "true"]
	set_top("Novo episódio", "close", [UI.mode_badge("studio")])
	set_steps(3)
	_list = UI.vbox(14)
	body.add_child(_list)
	_render()
	var back := UI.secondary("Voltar", func(): Nav.back())
	back.custom_minimum_size.x = RB.px(96)
	set_bottom([back, UI.primary("Próximo: Vídeo", _next)])


func _render() -> void:
	for c in _list.get_children():
		c.queue_free()
	var mode_id: String = Flow.draft["mode_id"]
	var m := Repo.mode(mode_id)
	var fits := Repo.arenas_for_mode(mode_id)
	var head := UI.vbox(2)
	head.add_child(UI.title("Arenas para %s" % m["name"], 22))
	var n := fits.size()
	head.add_child(UI.label("%s para este modo. %s" % ["1 serve" if n == 1 else "%d servem" % n, ArenaParts.needs_sentence(mode_id)], 14, 700, RB.LILAS))
	_list.add_child(head)

	var row := UI.hbox(10)
	var seg := UI.segmented(["Para este modo", "Ver todas"], 1 if show_all else 0, func(i): _set_all(i == 1))
	seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(seg)
	var eye := UI.icon_button("eye", "Esconder as arenas que não servem" if show_all else "Mostrar também as que não servem", func(): _set_all(not show_all))
	row.add_child(eye)
	_list.add_child(row)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", RB.pxi(12))
	grid.add_theme_constant_override("v_separation", RB.pxi(12))
	var shown := Repo.arenas() if show_all else fits
	# fitting arenas first, the faded ones after
	shown.sort_custom(func(a, b): return int(Repo.arena_fit(a, mode_id)["ok"]) > int(Repo.arena_fit(b, mode_id)["ok"]))
	for a in shown:
		grid.add_child(_card(a, mode_id))
	grid.add_child(_create_card())
	_list.add_child(grid)


func _set_all(on: bool) -> void:
	if on == show_all:
		return
	show_all = on
	_render()


func _card(a: Dictionary, mode_id: String) -> Control:
	var fit := Repo.arena_fit(a, mode_id)
	var sel: bool = fit["ok"] and a["id"] == Flow.draft["arena_id"]
	var p: PanelContainer
	if fit["ok"]:
		p = PanelContainer.new()
		p.add_theme_stylebox_override("panel", RB.box(RB.GEMA_CLARA if sel else RB.BRANCO, 18, 3, 4))
	else:
		var d := Widgets.DashedPanel.new()
		d.fill = RB.BRANCO
		d.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		p = d
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.focus_mode = Control.FOCUS_ALL
	p.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	p.tooltip_text = a["name"] if fit["ok"] else "%s. %s" % [a["name"], fit["reason"]]
	var v := UI.vbox(0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tm := MarginContainer.new()
	for s in ["left", "right", "top"]:
		tm.add_theme_constant_override("margin_" + s, RB.pxi(3))
	tm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb := ArenaThumb.make(a, 84)
	thumb.faded = not fit["ok"]
	tm.add_child(thumb)
	if sel:
		var badge := TextureRect.new()
		badge.texture = Icons.get_icon("check", 18, RB.INK, 3.2)
		badge.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
		var circ := PanelContainer.new()
		var csb := RB.flat(RB.FOLHA, 999)
		csb.border_color = RB.INK
		csb.set_border_width_all(RB.pxi(2.5))
		circ.add_theme_stylebox_override("panel", csb)
		circ.custom_minimum_size = Vector2(RB.px(32), RB.px(32))
		circ.add_child(badge)
		circ.mouse_filter = Control.MOUSE_FILTER_IGNORE
		thumb.add_child(circ)
		circ.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		circ.position += Vector2(-RB.px(10), RB.px(6))
	v.add_child(tm)
	var info := UI.vbox(6)
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_child(UI.label(a["name"], 15, 900, RB.INK if fit["ok"] else RB.LILAS))
	var chips := UI.chip_flow(4)
	chips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hosts := Repo.arena_modes(a)
	for mid in hosts:
		chips.add_child(UI.tag(ArenaParts.MODE_SHORT.get(mid, mid), fit["ok"] and mid == mode_id, not fit["ok"]))
	if hosts.is_empty():
		chips.add_child(UI.label("Ainda não serve para nenhum modo", 13, 700, RB.LILAS))
	info.add_child(chips)
	if not fit["ok"]:
		var why := UI.hbox(4)
		why.add_child(UI.icon("alert", 14, RB.INK))
		var wl := UI.label(fit["reason"], 13, 900)
		wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		why.add_child(wl)
		info.add_child(why)
	if sel:
		var edit := UI.button("Editar", "", "wand", 44)
		edit.tooltip_text = "Editar %s" % a["name"]
		edit.pressed.connect(func(): Nav.go("arena_editor", {"id": a["id"]}))
		info.add_child(edit)
	var im := MarginContainer.new()
	for s in ["left", "right"]:
		im.add_theme_constant_override("margin_" + s, RB.pxi(12))
	im.add_theme_constant_override("margin_top", RB.pxi(8))
	im.add_theme_constant_override("margin_bottom", RB.pxi(12))
	im.mouse_filter = Control.MOUSE_FILTER_IGNORE
	im.add_child(info)
	v.add_child(im)
	p.add_child(v)
	p.gui_input.connect(_card_input.bind(a, fit))
	return p


func _card_input(e: InputEvent, a: Dictionary, fit: Dictionary) -> void:
	var tap: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or e.is_action_pressed("ui_accept")
	if not tap:
		return
	if not fit["ok"]:
		toast("%s: %s. Edite a arena ou escolha outra." % [a["name"], fit["reason"].trim_prefix("Não serve: ")])
		return
	if Flow.draft["arena_id"] != a["id"]:
		Flow.draft["arena_id"] = a["id"]
		_render()


func _create_card() -> Control:
	var d := Widgets.DashedPanel.new()
	d.fill = RB.ALGODAO
	d.add_theme_stylebox_override("panel", RB.with_margins(StyleBoxEmpty.new(), 12, 16))
	d.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	d.custom_minimum_size.y = RB.px(150)
	var b := Button.new()
	b.theme_type_variation = "Ghost"
	b.tooltip_text = "Criar arena"
	b.text = "Criar arena"
	b.icon = Icons.get_icon("plus", 24, RB.INK, 2.8)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_font_override("font", RB.text_font(900))
	b.add_theme_font_size_override("font_size", RB.pxi(15))
	b.pressed.connect(func(): Nav.go("arena_editor", {"id": ""}))
	d.add_child(b)
	return d


func _next() -> void:
	var a := Repo.arena(Flow.draft["arena_id"])
	if a.is_empty() or not Repo.arena_fit(a, Flow.draft["mode_id"])["ok"]:
		toast("Escolha uma arena que sirva para este modo.")
		return
	Flow.remember_choices()
	Nav.go("video_previa")
