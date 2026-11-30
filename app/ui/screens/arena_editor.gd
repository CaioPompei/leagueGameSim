extends Screen
## Arena — editor (kept as approved in the caderno), plus the strip that says which modes the
## arena hosts and what is missing for the mode of this episode, with a one-tap fix.
##
## Canvas: tap places the selected piece, 1 finger drags, 2 fingers rotate. Every gesture has a
## button in the "selecionado" card (nudge arrows, rotate ±15°, duplicate, delete). Changes save
## on their own; delete happens at once with Desfazer.
##
## params: id (arena id, "" = new arena), mode (dev/screenshots only: sets the draft mode first).

var a: Dictionary = {}
var tool := "bumper"
var undo_stack: Array = []
var redo_stack: Array = []

var canvas: ArenaParts.Canvas
var _strip: VBoxContainer
var _palette: HBoxContainer
var _sel_card: VBoxContainer
var _undo_btn: Button
var _redo_btn: Button
var _title_btn: Button
var _name_edit: LineEdit
var _overlay: Control


func build() -> void:
	if params.has("mode"):
		Flow.set_mode(str(params["mode"]))
	var id := str(params.get("id", ""))
	a = Repo.arena(id) if id != "" else {}
	if a.is_empty():
		a = Repo.new_arena()
	a = a.duplicate(true)
	a.erase("builtin")
	_build_top()
	_strip = UI.vbox(6)
	body.add_child(UI.card(_strip, false, 12))

	var holder := PanelContainer.new()
	holder.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.AREIA, 22, 3, 4), 6, 6))
	canvas = ArenaParts.Canvas.new()
	canvas.arena = a
	canvas.custom_minimum_size = Vector2(RB.px(380 * 9.0 / 16.0), RB.px(380))
	canvas.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	canvas.tooltip_text = "Arena: toque para pôr a peça, arraste para mover, dois dedos giram"
	canvas.edit_began.connect(_snapshot)
	canvas.edited.connect(func(): _refresh_sel())
	canvas.committed.connect(_autosave)
	canvas.tapped_empty.connect(_place)
	canvas.selection_changed.connect(func(_i): _refresh_sel())
	holder.add_child(canvas)
	var hint := PanelContainer.new()
	var hsb := RB.flat(RB.BRANCO, 999)
	hsb.border_color = RB.INK
	hsb.set_border_width_all(RB.pxi(2))
	RB.with_margins(hsb, 10, 3)
	hint.add_theme_stylebox_override("panel", hsb)
	hint.add_child(UI.label("1 dedo arrasta · 2 dedos giram", 13, 800, RB.INK, false))
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hint)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position += Vector2(RB.px(8), -RB.px(8))
	body.add_child(holder)

	var pal_scroll := ScrollContainer.new()
	pal_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	pal_scroll.custom_minimum_size.y = RB.px(68)
	_palette = UI.hbox(8)
	pal_scroll.add_child(_palette)
	body.add_child(pal_scroll)

	_sel_card = UI.vbox(10)
	body.add_child(UI.card(_sel_card, false, 14))

	var done := UI.secondary("Pronto", _done)
	done.custom_minimum_size.x = RB.px(100)
	set_bottom([done, UI.primary("Testar 10 s", _test, "play")], "Salvo automaticamente · encaixe na grade ligado")

	var obs: Array = a["arena"]["obstacles"]
	if not obs.is_empty():
		canvas.selected = 0
		tool = str(obs[0].get("kind", "bumper"))
	_refresh_all()


# ------------------------------------------------------------------ top bar
func _build_top() -> void:
	top_bar = UI.hbox(10)
	top_bar.custom_minimum_size.y = RB.px(60)
	top_bar.add_child(UI.icon_button("back", "Voltar", func(): _done()))
	_title_btn = Button.new()
	_title_btn.theme_type_variation = "Ghost"
	_title_btn.text = a["name"]
	_title_btn.tooltip_text = "Renomear arena"
	_title_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_title_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title_btn.clip_text = true
	_title_btn.add_theme_font_override("font", RB.display_font())
	_title_btn.add_theme_font_size_override("font_size", RB.pxi(24))
	_title_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_btn.pressed.connect(_start_rename)
	top_bar.add_child(_title_btn)
	_name_edit = LineEdit.new()
	_name_edit.max_length = 24
	_name_edit.visible = false
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.tooltip_text = "Nome da arena"
	_name_edit.text_submitted.connect(func(_t): _end_rename())
	_name_edit.focus_exited.connect(_end_rename)
	top_bar.add_child(_name_edit)
	_undo_btn = UI.icon_button("undo", "Desfazer", func(): _undo())
	_redo_btn = UI.icon_button("redo", "Refazer", func(): _redo())
	top_bar.add_child(_undo_btn)
	top_bar.add_child(_redo_btn)
	header.add_child(top_bar)


func _start_rename() -> void:
	_name_edit.text = a["name"]
	_title_btn.visible = false
	_name_edit.visible = true
	_name_edit.grab_focus()
	_name_edit.select_all()


func _end_rename() -> void:
	if not _name_edit.visible:
		return
	var t := _name_edit.text.strip_edges()
	_name_edit.visible = false
	_title_btn.visible = true
	if t != "" and t != a["name"]:
		_snapshot()
		a["name"] = t
		_changed()


# ------------------------------------------------------------------ editing
func _snapshot() -> void:
	undo_stack.append(a.duplicate(true))
	if undo_stack.size() > 60:
		undo_stack.pop_front()
	redo_stack.clear()
	_refresh_undo()


func _undo() -> void:
	if undo_stack.is_empty():
		return
	redo_stack.append(a.duplicate(true))
	_restore(undo_stack.pop_back())


func _redo() -> void:
	if redo_stack.is_empty():
		return
	undo_stack.append(a.duplicate(true))
	_restore(redo_stack.pop_back())


func _restore(state: Dictionary) -> void:
	a = state
	canvas.arena = a
	if canvas.selected >= _obs().size():
		canvas.selected = _obs().size() - 1
	_autosave()
	_refresh_all()


func _changed() -> void:
	_autosave()
	_refresh_all()


func _autosave() -> void:
	a["id"] = Repo.save_arena(a)
	a["features"] = Repo.arena_features(a["arena"], a.get("lines", {}))
	_refresh_strip()


func _obs() -> Array:
	return a["arena"]["obstacles"]


func _sel() -> Dictionary:
	var i := canvas.selected
	return _obs()[i] if i >= 0 and i < _obs().size() else {}


func _place(w: Vector2) -> void:
	if not ArenaParts.PIECE_NAME.has(tool):
		canvas.select(-1)
		return
	_snapshot()
	_obs().append(ArenaParts.default_piece(tool, w.x, w.y))
	canvas.selected = _obs().size() - 1
	_changed()


func _pick_tool(kind: String) -> void:
	match kind:
		"finish":
			_snapshot()
			if a.get("lines", {}).has("finish_y"):
				a["lines"] = {}
				_changed()
				toast("Chegada removida", "Desfazer", _undo)
				return
			a["lines"] = {"start_y": 14.0, "finish_y": 2.0}
			_changed()
		"platform":
			_snapshot()
			a["arena"]["walls"] = not a["arena"].get("walls", true)
			if not a["arena"]["walls"]:
				a["floor"] = "#3B3550"
			_changed()
		_:
			tool = kind
			var s := _sel()
			if not s.is_empty() and s.get("kind") != kind:
				canvas.select(-1)
			_refresh_palette()
			_refresh_sel()


func _fix(need: String) -> void:
	_snapshot()
	match need:
		"finish":
			a["lines"] = {"start_y": 14.0, "finish_y": 2.0}
		"platform":
			a["arena"]["walls"] = false
			a["floor"] = "#3B3550"
		"open":
			a["arena"]["obstacles"] = _obs().filter(func(o): return o.get("kind") != "spinner")
			canvas.selected = -1
	_changed()


func _nudge(d: Vector2) -> void:
	var s := _sel()
	if s.is_empty():
		return
	_snapshot()
	var w := canvas.snap(Vector2(s["x"], s["y"]) + d * ArenaParts.GRID)
	s["x"] = w.x
	s["y"] = w.y
	_changed()


func _rotate(deg: float) -> void:
	var s := _sel()
	if s.is_empty():
		return
	_snapshot()
	s["angle"] = float(s.get("angle", 0.0)) + deg_to_rad(deg)
	_changed()


func _tune(step: float) -> void:
	var s := _sel()
	if s.is_empty():
		return
	_snapshot()
	match str(s.get("kind")):
		"bumper":
			s["bounce"] = clampf(snappedf(float(s.get("bounce", 0.6)) + step * 0.06, 0.06), 0.3, 1.2)
		"spinner":
			s["spin"] = clampf(float(s.get("spin", 2.0)) + step * 0.4, 0.4, 4.0)
		_:
			s["w"] = clampf(float(s.get("w", 2.0)) + step * 0.5, 0.5, 8.0)
	_changed()


func _duplicate() -> void:
	var s := _sel()
	if s.is_empty():
		return
	_snapshot()
	var c := s.duplicate(true)
	var w := canvas.snap(Vector2(c["x"] + 1.0, c["y"] + 1.0))
	c["x"] = w.x
	c["y"] = w.y
	_obs().append(c)
	canvas.selected = _obs().size() - 1
	_changed()


func _delete() -> void:
	var s := _sel()
	if s.is_empty():
		return
	_snapshot()
	var name: String = ArenaParts.PIECE_NAME.get(str(s.get("kind")), "Peça")
	_obs().remove_at(canvas.selected)
	canvas.selected = -1
	_changed()
	toast("%s apagad%s" % [name, "a" if name in ["Parede", "Hélice"] else "o"], "Desfazer", _undo)


# ------------------------------------------------------------------ refresh
func _refresh_all() -> void:
	canvas.arena = a
	canvas.queue_redraw()
	_title_btn.text = a["name"]
	_refresh_undo()
	_refresh_strip()
	_refresh_palette()
	_refresh_sel()


func _refresh_undo() -> void:
	_undo_btn.disabled = undo_stack.is_empty()
	_redo_btn.disabled = redo_stack.is_empty()


func _refresh_strip() -> void:
	for c in _strip.get_children():
		c.queue_free()
	var probe := a.duplicate()
	probe["features"] = Repo.arena_features(a["arena"], a.get("lines", {}))
	var mode_id: String = Flow.draft["mode_id"]
	var fit := Repo.arena_fit(probe, mode_id)
	if not fit["ok"]:
		var need: String = fit["missing"][0]
		var row := UI.hbox(8)
		var warn := PanelContainer.new()
		var wsb := RB.flat(Color("#FFE0C2"), 999)
		wsb.border_color = RB.INK
		wsb.set_border_width_all(RB.pxi(2))
		RB.with_margins(wsb, 10, 4)
		warn.add_theme_stylebox_override("panel", wsb)
		warn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var wh := UI.hbox(6)
		wh.add_child(UI.icon("alert", 14))
		var wl := UI.label("%s: falta %s" % [Repo.mode(mode_id)["name"], ArenaParts.NEED_PIECE[need]], 13, 800)
		wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wh.add_child(wl)
		warn.add_child(wh)
		row.add_child(warn)
		var fix := UI.button(ArenaParts.NEED_FIX[need], "", "", 44)
		fix.add_theme_stylebox_override("normal", RB.with_margins(RB.box(RB.GEMA, 999, 2.5, 3), 14, 0))
		fix.add_theme_stylebox_override("hover", RB.with_margins(RB.box(RB.GEMA.lightened(0.06), 999, 2.5, 3), 14, 0))
		fix.add_theme_font_size_override("font_size", RB.pxi(14))
		fix.pressed.connect(_fix.bind(need))
		row.add_child(fix)
		_strip.add_child(row)
	var chips := UI.chip_flow(6)
	var hosts := Repo.arena_modes(probe)
	for mid in hosts:
		chips.add_child(UI.tag(ArenaParts.MODE_SHORT.get(mid, mid), true))
	if hosts.is_empty():
		chips.add_child(UI.label("Ainda não serve para nenhum modo", 13, 700, RB.LILAS))
	_strip.add_child(chips)


func _refresh_palette() -> void:
	for c in _palette.get_children():
		c.queue_free()
	var has_finish: bool = a.get("lines", {}).has("finish_y")
	var is_platform: bool = not a["arena"].get("walls", true)
	for p in ArenaParts.PIECES:
		var kind: String = p[0]
		var on := kind == tool or (kind == "finish" and has_finish) or (kind == "platform" and is_platform)
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = on
		b.text = p[1]
		b.icon = Icons.get_icon(p[2], 20, RB.INK, 2.6)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.custom_minimum_size = Vector2(RB.px(76), RB.px(62))
		b.add_theme_font_override("font", RB.text_font(800))
		b.add_theme_font_size_override("font_size", RB.pxi(13))
		var bg := RB.GEMA_CLARA if on else RB.BRANCO
		var sb := RB.with_margins(RB.box(bg, 14, 2.5, 3), 4, 6)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.add_theme_stylebox_override("hover_pressed", sb)
		var tips := {"finish": "Tirar a chegada" if has_finish else "Pôr linhas de largada e chegada",
			"platform": "Voltar a ter paredes" if is_platform else "Virar plataforma sem paredes (Último de Pé)"}
		b.tooltip_text = tips.get(kind, "Pôr %s: toque na arena" % p[1].to_lower())
		b.pressed.connect(_pick_tool.bind(kind))
		_palette.add_child(b)


func _refresh_sel() -> void:
	for c in _sel_card.get_children():
		c.queue_free()
	var s := _sel()
	if s.is_empty():
		var name: String = ArenaParts.PIECE_NAME.get(tool, "peça")
		_sel_card.add_child(UI.label("Nenhuma peça selecionada", 15, 900))
		_sel_card.add_child(UI.label("Toque numa peça para editar, ou num espaço vazio da arena para pôr %s." % ("um " + name.to_lower() if name == "Rebatedor" else "uma " + name.to_lower()), 14, 700, RB.LILAS))
		return
	var kind := str(s.get("kind"))
	var name2: String = ArenaParts.PIECE_NAME.get(kind, "Peça")
	var top := UI.hbox(8)
	var t := UI.label("%s selecionad%s" % [name2, "o" if kind == "bumper" else "a"], 15, 900)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UI.icon_button("copy", "Duplicar peça", func(): _duplicate()))
	top.add_child(UI.icon_button("trash", "Apagar peça", func(): _delete()))
	_sel_card.add_child(top)

	if kind != "bumper":
		var rot := UI.hbox(8)
		var l := UI.button("−15°", "", "rotl", 48)
		l.tooltip_text = "Girar 15° para a esquerda"
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.pressed.connect(_rotate.bind(-ArenaParts.ROT_STEP))
		rot.add_child(l)
		var r := UI.button("+15°", "", "rotr", 48)
		r.tooltip_text = "Girar 15° para a direita"
		r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r.pressed.connect(_rotate.bind(ArenaParts.ROT_STEP))
		rot.add_child(r)
		_sel_card.add_child(rot)
	var tune_label := ""
	match kind:
		"bumper":
			tune_label = "Força %s×" % String.num(float(s.get("bounce", 0.6)) / 0.6, 1)
		"spinner":
			tune_label = "Giro %s" % String.num(float(s.get("spin", 2.0)), 1)
		_:
			tune_label = "Tamanho %s m" % String.num(float(s.get("w", 2.0)), 1)
	var row := UI.hbox(8)
	var tl := UI.label(tune_label, 15, 900, RB.INK, false)
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var what: String = {"bumper": "força", "spinner": "giro", "wall": "comprimento"}.get(kind, "")
	row.add_child(tl)
	row.add_child(UI.icon_button("minus", "Menos %s" % what, func(): _tune(-1)))
	row.add_child(UI.icon_button("plus", "Mais %s" % what, func(): _tune(1)))
	_sel_card.add_child(row)

	var move := UI.hbox(8)
	var ml := UI.label("Mover", 14, 800, RB.LILAS, false)
	ml.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	move.add_child(ml)
	for d in [["left", Vector2.LEFT, "Mover para a esquerda"], ["up", Vector2.UP, "Mover para cima"], ["down", Vector2.DOWN, "Mover para baixo"], ["right", Vector2.RIGHT, "Mover para a direita"]]:
		var b := UI.icon_button("dot", d[2], _nudge.bind(d[1]))
		b.icon = ArenaParts.arrow(d[0], 22)
		move.add_child(b)
	_sel_card.add_child(move)


# ------------------------------------------------------------------ bottom actions
func _untouched_new() -> bool:
	return str(a.get("id", "")) == "" and undo_stack.is_empty()


func _done() -> void:
	_end_rename()
	if _untouched_new():
		Nav.back()
		return
	_autosave()
	if Repo.arena_fit(Repo.arena(a["id"]), Flow.draft["mode_id"])["ok"]:
		Flow.draft["arena_id"] = a["id"]
	Nav.back()


func on_back() -> bool:
	if is_instance_valid(_overlay):
		_close_test()
		return true
	if _untouched_new():
		return false
	_autosave()
	if Repo.arena_fit(Repo.arena(a["id"]), Flow.draft["mode_id"])["ok"]:
		Flow.draft["arena_id"] = a["id"]
	return false


func _test() -> void:
	_autosave()
	var saved := Repo.arena(a["id"])
	var mode_id: String = Flow.draft["mode_id"]
	if not Repo.arena_fit(saved, mode_id)["ok"]:
		var hosts := Repo.arena_modes(saved)
		if hosts.is_empty():
			toast("Ponha uma chegada ou vire plataforma para testar.")
			return
		mode_id = hosts[0]
	if not Game.extension_available():
		toast("O simulador não está disponível neste aparelho.")
		return
	var params_for: Dictionary = Flow.draft["params"] if mode_id == Flow.draft["mode_id"] else {}
	var cfg := Repo.build_config(Flow.draft["roster"], mode_id, params_for, a["id"], Flow.random_seed(), a["name"], "Teste de 10 s")
	_overlay = Control.new()
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = RB.INK
	_overlay.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: Control = load("res://scripts/match.gd").new()
	m.set("cfg", cfg)
	_overlay.add_child(m)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var c = m.get("controls")
	if c is Control:
		c.visible = false
	var close := UI.icon_button("close", "Fechar teste", func(): _close_test(), RB.BRANCO, 48)
	_overlay.add_child(close)
	close.position = Vector2(RB.px(16), RB.px(16))
	var ov := _overlay
	get_tree().create_timer(10.0).timeout.connect(func():
		if is_instance_valid(ov) and ov == _overlay:
			_close_test()
			toast("Fim do teste. Gostou? Toque em Pronto."))


func _close_test() -> void:
	if is_instance_valid(_overlay):
		_overlay.queue_free()
	_overlay = null
