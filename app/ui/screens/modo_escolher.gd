extends Screen
## Studio, step 2 (Modo): which game. Comes before the arena because the mode decides which arenas
## fit; each card says how many arenas host it. The last episode's mode comes picked, and the
## picked card holds "Ajustar regras".

var _list: VBoxContainer


func build() -> void:
	set_top("Novo episódio", "close", [UI.mode_badge("studio")])
	set_steps(2)
	body.add_child(UI.title("Qual é o jogo?", 24))
	_list = UI.vbox(14)
	body.add_child(_list)
	Flow.set_mode(str(Flow.draft.get("mode_id", "race")))
	_refresh()
	set_bottom([UI.secondary("Voltar", func(): Nav.back()), UI.primary("Próximo: Arena", func(): Nav.go("arena_escolher"))])


func _refresh() -> void:
	for c in _list.get_children():
		c.queue_free()
	var current := str(Flow.draft.get("mode_id", "race"))
	var last := str(Repo.stats.get("last_mode", ""))
	for m in Repo.modes():
		_list.add_child(_card(m, m["id"] == current, m["id"] == last and int(Repo.stats.get("episode", 0)) > 0))


func _card(m: Dictionary, picked: bool, was_last: bool) -> Control:
	var v := UI.vbox(12)
	var h := UI.hbox(14)
	h.add_child(_art(m))
	var tv := UI.vbox(3)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UI.title(m["name"], 22))
	tv.add_child(UI.label(m["tagline"], 14, 800))
	var n := Repo.arenas_for_mode(m["id"]).size()
	var meta := UI.hbox(5)
	meta.add_child(UI.icon("clock", 14, RB.LILAS))
	meta.add_child(UI.label("%s · %d %s" % [m["duration"], n, "arena" if n == 1 else "arenas"], 13, 800, RB.LILAS, false))
	tv.add_child(meta)
	if was_last:
		tv.add_child(UI.tag("Usado no último episódio", true))
	h.add_child(tv)
	v.add_child(h)
	if picked:
		var adj := UI.secondary("Ajustar regras", func(): Nav.go("modo_ajustar", {"mode_id": m["id"]}), "wand")
		adj.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(adj)
		var c := UI.card(v, true, 14)
		c.tooltip_text = "%s (escolhido)" % m["name"]
		return c
	return UI.tap_card(v, RB.BRANCO, func():
		Flow.set_mode(m["id"])
		_refresh(), "Escolher %s" % m["name"], 18, 4, 14)


## Small framed preview of the first arena that hosts the mode.
func _art(m: Dictionary) -> Control:
	var fits := Repo.arenas_for_mode(m["id"])
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", RB.box(RB.ALGODAO, 16, 2.5, 0))
	p.custom_minimum_size = Vector2(RB.px(92), RB.px(92))
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	p.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	if not fits.is_empty():
		var t := ArenaThumb.make(fits[0], 92)
		var roster := []
		for id in Flow.draft.get("roster", []).slice(0, 3):
			roster.append(Repo.competitor(str(id)))
		t.roster = roster
		p.add_child(t)
	return p
