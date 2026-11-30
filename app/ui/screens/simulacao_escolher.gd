extends Screen
## Simulação, one screen: "Surpreenda-me" or a mode; roster and arena come suggested and changing
## them is optional. "Assistir agora" is the only primary.

var _mode_box: HFlowContainer
var _roster_box: Control
var _arena_box: Control


func build() -> void:
	if Flow.draft.get("from_sim", false) == false or params.get("fresh", true):
		Flow.suggest_sim(Repo.stats.get("last_mode", "race"))
	set_top("Assistir uma partida", "back", [UI.mode_badge("sim")])

	var surprise := UI.hbox(14)
	surprise.add_child(UI.icon("shuffle", 30))
	var sv := UI.vbox(2)
	sv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sv.add_child(UI.title("Surpreenda-me", 24))
	sv.add_child(UI.label("Sorteia modo, elenco e arena e já começa", 13, 800))
	surprise.add_child(sv)
	surprise.add_child(UI.icon("play", 22))
	body.add_child(UI.tap_card(surprise, RB.CEU, func():
		Flow.suggest_sim("")
		_watch(), "Surpreenda-me", 18, 4, 14))

	body.add_child(UI.label("Ou escolha o modo", 15, 900))
	_mode_box = HFlowContainer.new()
	body.add_child(_mode_box)

	_roster_box = UI.vbox(0)
	body.add_child(_roster_box)
	_arena_box = UI.vbox(0)
	body.add_child(_arena_box)
	_refresh()
	set_bottom([UI.primary("Assistir agora", _watch, "play")], "Tudo já sugerido. Trocar é opcional.")


func _refresh() -> void:
	for c in _mode_box.get_children():
		c.queue_free()
	for c in _roster_box.get_children():
		c.queue_free()
	for c in _arena_box.get_children():
		c.queue_free()
	var row := UI.hbox(8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for m in Repo.modes():
		var on: bool = m["id"] == Flow.draft["mode_id"]
		var v := UI.vbox(2)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var ic := UI.icon("check" if on else "flag", 16)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(ic)
		var l := UI.label(m["name"], 13, 900)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		var card := UI.tap_card(v, RB.GEMA_CLARA if on else RB.BRANCO, _pick_mode.bind(m["id"]),
			m["name"] + (" (escolhido)" if on else ""), 16, 0, 8, 2.5)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = RB.px(62)
		row.add_child(card)
	_mode_box.add_child(row)
	row.custom_minimum_size.x = get_viewport_rect().size.x - RB.px(SIDE * 2)

	# Suggested roster
	var rv := UI.vbox(12)
	var rh := UI.hbox(8)
	var rt := UI.label("Elenco sugerido · %d" % Flow.draft["roster"].size(), 15, 900)
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rh.add_child(rt)
	var swap := UI.button("Trocar", "", "shuffle", 44)
	swap.tooltip_text = "Trocar o elenco por outro sorteio"
	swap.pressed.connect(_reroll_roster)
	rh.add_child(swap)
	rv.add_child(rh)
	var faces := UI.avatar_row(Flow.draft["roster"], 40, 0)
	faces.alignment = BoxContainer.ALIGNMENT_CENTER
	for f in faces.get_children():
		f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_child(faces)
	_roster_box.add_child(UI.card(rv))

	# Suggested arena
	var a := Repo.arena(Flow.draft["arena_id"])
	var ah := UI.hbox(14)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", RB.box(RB.INK, 14, 2.5, 0))
	frame.custom_minimum_size = Vector2(RB.px(72), RB.px(72))
	var th := ArenaThumb.make(a, 72)
	frame.add_child(th)
	ah.add_child(frame)
	var av := UI.vbox(2)
	av.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	av.alignment = BoxContainer.ALIGNMENT_CENTER
	av.add_child(UI.label(a.get("name", "—"), 15, 900))
	av.add_child(UI.label("Arena sugerida para %s" % Repo.mode(Flow.draft["mode_id"])["name"], 13, 700, RB.LILAS))
	ah.add_child(av)
	var aswap := UI.button("Trocar", "", "", 44)
	aswap.tooltip_text = "Trocar por outra arena que serve para este modo"
	aswap.pressed.connect(_next_arena)
	aswap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ah.add_child(aswap)
	_arena_box.add_child(UI.card(ah))


func _pick_mode(id: String) -> void:
	var roster: Array = Flow.draft["roster"]
	Flow.suggest_sim(id)
	Flow.draft["roster"] = roster
	_refresh()


func _reroll_roster() -> void:
	var s := Repo.suggest(Flow.draft["mode_id"], Flow.rng)
	Flow.draft["roster"] = s["roster"]
	_refresh()


func _next_arena() -> void:
	var fits := Repo.arenas_for_mode(Flow.draft["mode_id"])
	if fits.size() <= 1:
		toast("Esta é a única arena que serve para este modo.")
		return
	var idx := 0
	for i in fits.size():
		if fits[i]["id"] == Flow.draft["arena_id"]:
			idx = i
	Flow.draft["arena_id"] = fits[(idx + 1) % fits.size()]["id"]
	_refresh()


func _watch() -> void:
	Repo.stats["last_mode"] = Flow.draft["mode_id"]
	Repo.save()
	Nav.go("simulacao_assistir")
