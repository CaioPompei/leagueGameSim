extends Screen
## Biblioteca: text tabs with counts (Competidores, Arenas, Modos, Vídeos). Tapping a row selects
## it and shows its actions; "Duplicar e remixar" is the main one. Deleting happens at once with
## a "Desfazer" toast, never a dialog.
##
## params: tab = competidores | arenas | modos | videos; demo = 1 adds sample videos in memory
## (screenshots only, never saved).

const TABS := [["competidores", "Competidores"], ["arenas", "Arenas"], ["modos", "Modos"], ["videos", "Vídeos"]]
const FILTERS := [["usados", "Mais usados"], ["recentes", "Recentes"], ["favoritos", "Favoritos"]]

var _tab := "competidores"
var _filter := "usados"
var _query := ""
var _selected := ""
var _search: LineEdit
var _tabs_box: HBoxContainer
var _demo_videos: Array = []


func build() -> void:
	_tab = str(params.get("tab", "competidores"))
	if params.has("selected"):
		_selected = str(params["selected"])
	if str(params.get("demo", "")) == "1":
		_demo_videos = _sample_videos()
	var top := UI.hbox(10)
	top.custom_minimum_size.y = RB.px(60)
	var t := UI.title("Biblioteca", 30)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(t)
	top.add_child(UI.icon_button("search", "Buscar na biblioteca", _toggle_search))
	top.add_child(UI.icon_button("plus", "Criar novo", _create))
	header.add_child(top)
	_search = LineEdit.new()
	_search.placeholder_text = "Buscar pelo nome"
	_search.custom_minimum_size.y = RB.px(48)
	_search.clear_button_enabled = true
	_search.visible = false
	_search.text_changed.connect(func(s):
		_query = s.strip_edges().to_lower()
		_refresh_list())
	header.add_child(_search)
	var ts := ScrollContainer.new()
	ts.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ts.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	ts.custom_minimum_size.y = RB.px(50)
	_tabs_box = UI.hbox(4)
	ts.add_child(_tabs_box)
	header.add_child(ts)
	var line := ColorRect.new()
	line.color = RB.LINHA
	line.custom_minimum_size.y = RB.px(2)
	header.add_child(line)
	Repo.changed.connect(_on_repo_changed)
	_refresh_all()
	set_tabs("biblioteca")


func _on_repo_changed(_kind: String) -> void:
	if is_inside_tree():
		_refresh_all()


func _refresh_all() -> void:
	_refresh_tabs()
	_refresh_list()


func _videos() -> Array:
	return Repo.videos() + _demo_videos


func _count(tab: String) -> int:
	match tab:
		"competidores": return Repo.competitors().size()
		"arenas": return Repo.arenas().size()
		"modos": return Repo.modes().size()
	return _videos().size()


func _refresh_tabs() -> void:
	for c in _tabs_box.get_children():
		c.queue_free()
	for tb in TABS:
		var on: bool = tb[0] == _tab
		var b := Button.new()
		b.theme_type_variation = "Ghost"
		b.custom_minimum_size = Vector2(RB.px(60), RB.px(48))
		b.tooltip_text = "%s, %d" % [tb[1], _count(tb[0])]
		var v := UI.vbox(4)
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_END
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var h := UI.hbox(5)
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(UI.label(tb[1], 15, 900 if on else 800, RB.INK if on else RB.LILAS, false))
		h.add_child(UI.label(str(_count(tb[0])), 13, 800, RB.INK if on else RB.LILAS, false))
		v.add_child(h)
		var bar := ColorRect.new()
		bar.color = RB.INK if on else Color.TRANSPARENT
		bar.custom_minimum_size.y = RB.px(3)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(bar)
		b.add_child(v)
		b.custom_minimum_size.x = h.get_combined_minimum_size().x + RB.px(20)
		b.pressed.connect(func():
			_tab = tb[0]
			_selected = ""
			_refresh_all())
		_tabs_box.add_child(b)


func _refresh_list() -> void:
	for c in body.get_children():
		c.queue_free()
	match _tab:
		"competidores": _list_competitors()
		"arenas": _list_arenas()
		"modos": _list_modes()
		_: _list_videos()


func _matches(name: String) -> bool:
	return _query == "" or name.to_lower().contains(_query)


# ------------------------------------------------------------------ competitors
func _list_competitors() -> void:
	var chips := UI.chip_flow(8)
	for f in FILTERS:
		var b := UI.button(f[1], "Chip", "check" if f[0] == _filter else ("star" if f[0] == "favoritos" else ""))
		b.toggle_mode = true
		b.button_pressed = f[0] == _filter
		b.pressed.connect(func():
			_filter = f[0]
			_refresh_list())
		chips.add_child(b)
	body.add_child(chips)
	var list := Repo.competitors().filter(func(c): return _matches(c["name"]))
	match _filter:
		"usados":
			list.sort_custom(func(a, b): return int(a.get("uses", 0)) > int(b.get("uses", 0)))
		"recentes":
			list.reverse()
		"favoritos":
			list = list.filter(func(c): return c.get("favorite", false))
	if list.is_empty():
		var msg := "Toque na estrela de um competidor para guardá-lo aqui." if _filter == "favoritos" else "Nenhum competidor com esse nome."
		if Repo.competitors().is_empty():
			body.add_child(BiblioParts.empty_state("Nenhum competidor ainda", "Crie o primeiro e ele aparece aqui para todos os episódios.", "Criar competidor", _create))
		else:
			body.add_child(_hint(msg))
		return
	for c in list:
		var id: String = c["id"]
		var uses := int(c.get("uses", 0))
		var sub := "Criado agora" if uses == 0 and not c.get("builtin", false) else ("Usado em %d %s" % [uses, "episódio" if uses == 1 else "episódios"] if uses > 0 else "Ainda não jogou")
		var actions: Control = null
		if id == _selected:
			actions = _actions(
				func():
					var nid := Repo.duplicate_competitor(id)
					Nav.go("elenco_editar", {"id": nid}),
				func(): Nav.go("elenco_editar", {"id": id}),
				func():
					var token := Repo.delete_competitor(id)
					_selected = ""
					toast("%s foi apagado" % c["name"], "Desfazer", func(): Repo.undo_delete_competitor(token)),
				c["name"], c.get("favorite", false), func(): Repo.set_favorite(id, not c.get("favorite", false)))
		var av := Avatar.make(c, 44)
		body.add_child(BiblioParts.row(av, c["name"], sub, id == _selected, _select.bind(id), _select.bind(id), actions))


func _select(id: String) -> void:
	_selected = "" if _selected == id else id
	_refresh_list()


## Actions under a selected row: Duplicar e remixar (main), Editar, and delete (undo toast).
func _actions(dup: Callable, edit: Callable, del: Callable, name: String, fav := false, fav_cb := Callable()) -> Control:
	var col := UI.vbox(8)
	var d := UI.button("Duplicar e remixar", "Primary", "copy", 48)
	d.add_theme_font_size_override("font_size", RB.pxi(15))
	d.pressed.connect(dup)
	col.add_child(d)
	var h := UI.hbox(8)
	col.add_child(h)
	if edit.is_valid():
		var e := UI.button("Editar", "", "wand", 48)
		e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		e.add_theme_font_size_override("font_size", RB.pxi(15))
		e.pressed.connect(edit)
		h.add_child(e)
	if fav_cb.is_valid():
		var f := UI.icon_button("star", "Tirar dos favoritos" if fav else "Favoritar %s" % name, fav_cb, RB.GEMA if fav else RB.BRANCO)
		h.add_child(f)
	if del.is_valid():
		h.add_child(UI.icon_button("trash", "Apagar %s" % name, del))
	return col


# ------------------------------------------------------------------ arenas
func _list_arenas() -> void:
	var list := Repo.arenas().filter(func(a): return _matches(a["name"]))
	if list.is_empty():
		body.add_child(_hint("Nenhuma arena com esse nome."))
		return
	for a in list:
		var id: String = a["id"]
		var names := []
		for mid in Repo.arena_modes(a):
			names.append(Repo.mode(mid)["name"])
		var sub := "Serve para " + ", ".join(names) if not names.is_empty() else "Ainda não serve para nenhum modo"
		var actions: Control = null
		if id == _selected:
			actions = _actions(
				func():
					var copy: Dictionary = a.duplicate(true)
					copy["id"] = ""
					copy["name"] = "%s 2" % a["name"]
					var nid := Repo.save_arena(copy)
					Nav.go("arena_editor", {"id": nid}),
				func(): Nav.go("arena_editor", {"id": id}),
				Callable(), a["name"])
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", RB.box(RB.INK, 12, 2.5, 0))
		frame.custom_minimum_size = Vector2(RB.px(52), RB.px(52))
		frame.add_child(ArenaThumb.make(a, 52))
		body.add_child(BiblioParts.row(frame, a["name"], sub, id == _selected, _select.bind(id), _select.bind(id), actions))


# ------------------------------------------------------------------ modes
func _list_modes() -> void:
	for m in Repo.modes():
		if not _matches(m["name"]):
			continue
		var v := UI.vbox(10)
		var h := UI.hbox(12)
		h.add_child(UI.icon(m.get("icon", "flag"), 26))
		var tv := UI.vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(UI.title(m["name"], 20))
		tv.add_child(UI.label(m["tagline"], 14, 700, RB.LILAS))
		var n := Repo.arenas_for_mode(m["id"]).size()
		tv.add_child(UI.label("%s · %d %s" % [m["duration"], n, "arena" if n == 1 else "arenas"], 13, 700, RB.LILAS))
		h.add_child(tv)
		v.add_child(h)
		var mid: String = m["id"]
		var b := UI.secondary("Ajustar regras", func():
			Flow.set_mode(mid)
			Nav.go("modo_ajustar"), "wand")
		v.add_child(b)
		body.add_child(UI.card(v))


# ------------------------------------------------------------------ videos
func _list_videos() -> void:
	var list := _videos().filter(func(v): return _matches(str(v.get("title", ""))))
	if _videos().is_empty():
		body.add_child(BiblioParts.empty_state("Nenhum vídeo ainda",
			"Os episódios que você exportar aparecem aqui, prontos para postar de novo.",
			"Fazer meu primeiro episódio", func(): Flow.start_studio()))
		return
	if list.is_empty():
		body.add_child(_hint("Nenhum vídeo com esse nome."))
		return
	for v in list:
		var id: String = v["id"]
		var exported: bool = v.get("status", "") == "exported"
		var m := Repo.mode(v.get("mode_id", "race"))
		var sub := "%s · %s · %s" % [m["name"], BiblioParts.mmss(v.get("seconds", 0)), "Exportado" if exported else "Rascunho"]
		var actions: Control = null
		if id == _selected:
			actions = _video_actions(v)
		var frame := PanelContainer.new()
		frame.add_theme_stylebox_override("panel", RB.box(RB.INK, 10, 2.5, 0))
		frame.custom_minimum_size = Vector2(RB.px(44), RB.px(64))
		frame.add_child(ArenaThumb.make(Repo.arena(v.get("arena_id", "")), 64))
		var dot := UI.icon("dot", 12, RB.FOLHA if exported else RB.LARANJA)
		dot.position = Vector2(RB.px(30), RB.px(-6))
		frame.add_child(dot)
		var title := "%s · ep. %d" % [v.get("title", "Episódio"), int(v.get("episode", 1))]
		body.add_child(BiblioParts.row(frame, title, sub, id == _selected, _select.bind(id), _select.bind(id), actions))


func _video_actions(v: Dictionary) -> Control:
	var id: String = v["id"]
	var h := UI.hbox(8)
	var open := UI.button("Abrir", "Primary", "play", 48)
	open.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	open.pressed.connect(func(): Nav.go("video_pronto", {"video_id": id, "from_library": true}))
	h.add_child(open)
	var remix := UI.button("Remixar", "", "copy", 48)
	remix.tooltip_text = "Abrir no Studio com o mesmo elenco, modo e arena"
	remix.pressed.connect(func():
		Flow.draft = {
			"roster": v.get("roster", Flow.most_used(6)), "mode_id": v.get("mode_id", "race"),
			"params": v.get("params", Repo.mode_defaults(v.get("mode_id", "race"))), "arena_id": v.get("arena_id", ""),
			"seed": Flow.random_seed(), "from_sim": false, "visual": Flow.default_visual(),
		}
		Nav.go("video_previa"))
	h.add_child(remix)
	h.add_child(UI.icon_button("trash", "Apagar %s" % v.get("title", "vídeo"), func():
		_selected = ""
		if v.get("demo", false):
			_demo_videos = _demo_videos.filter(func(x): return x["id"] != id)
			_refresh_all()
			toast("%s foi apagado" % v.get("title", "Vídeo"))
			return
		var token := Repo.delete_video(id)
		toast("%s foi apagado" % v.get("title", "Vídeo"), "Desfazer", func(): Repo.undo_delete_video(token))))
	return h


# ------------------------------------------------------------------ misc
func _hint(text: String) -> Control:
	var l := UI.label(text, 15, 700, RB.LILAS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var m := UI.vbox(0)
	m.add_child(UI.spacer(30))
	m.add_child(l)
	return m


func _toggle_search() -> void:
	_search.visible = not _search.visible
	if _search.visible:
		_search.grab_focus()
	else:
		_search.text = ""
		_query = ""
		_refresh_list()


func _create() -> void:
	match _tab:
		"competidores": Nav.go("elenco_editar", {"id": ""})
		"arenas": Nav.go("arena_editor", {"id": ""})
		"modos": Nav.go("modo_escolher")
		_: Flow.start_studio()


func _sample_videos() -> Array:
	return [
		{"id": "demo-1", "demo": true, "title": "A Grande Fuga", "episode": 7, "mode_id": "last_standing", "arena_id": "ringue-encolhe", "seconds": 58, "status": "exported"},
		{"id": "demo-2", "demo": true, "title": "Corrida do Confete", "episode": 6, "mode_id": "race", "arena_id": "pista-confete", "seconds": 44, "status": "exported"},
		{"id": "demo-3", "demo": true, "title": "Ninguém Segura", "episode": 8, "mode_id": "red_light", "arena_id": "rua-do-semaforo", "seconds": 71, "status": "draft"},
	]
