extends Screen
## Simulação result: podium with the winner up top. "Nova partida" is the primary, "Jogar de
## novo" replays the same one, and "Ir para o Studio" is its own card, away from the play
## buttons, so it isn't tapped by mistake.


func build() -> void:
	set_top("Resultado", "close", [UI.mode_badge("sim")])
	var ranking: Array = params.get("ranking", Flow.draft.get("roster", []))
	var winner := Repo.competitor(str(ranking[0])) if not ranking.is_empty() else {}
	var t := UI.title("%s venceu!" % winner.get("name", "Alguém"), 32)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var mode := Repo.mode(Flow.draft["mode_id"])
	var lc := int(params.get("lead_changes", 0))
	var meta := "%s · %s · %d %s" % [mode["name"], _mmss(float(params.get("seconds", 0))), lc, "virada" if lc == 1 else "viradas"]
	var ml := UI.label(meta, 14, 700, RB.LILAS)
	ml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(ml)
	body.add_child(_podium(ranking))

	var sv := UI.hbox(14)
	var tile := PanelContainer.new()
	tile.add_theme_stylebox_override("panel", RB.box(RB.TOMATE, 14, 2.5, 0))
	tile.custom_minimum_size = Vector2(RB.px(52), RB.px(52))
	tile.add_child(UI.icon("film", 24))
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sv.add_child(tile)
	var tv := UI.vbox(2)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UI.title("Ir para o Studio", 22))
	tv.add_child(UI.label("Vira vídeo com esta mesma partida, já preenchida", 13, 700, RB.LILAS))
	sv.add_child(tv)
	sv.add_child(UI.icon("chev", 24))
	body.add_child(UI.spacer(4))
	body.add_child(UI.tap_card(sv, RB.BRANCO, func(): Flow.simulation_to_studio(), "Ir para o Studio com esta partida"))

	var again := UI.secondary("Jogar de novo", func(): Nav.replace("simulacao_assistir"), "rew")
	again.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fresh := UI.primary("Nova partida", func():
		Flow.suggest_sim(Flow.draft["mode_id"])
		Nav.replace("simulacao_assistir"), "shuffle")
	set_bottom([again, fresh])


func _podium(ranking: Array) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", RB.pxi(8))
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	var order := [1, 0, 2]
	var heights := {0: 150.0, 1: 104.0, 2: 80.0}
	var colors := {0: RB.GEMA, 1: Color("#D9D3E0"), 2: Color("#E8A86A")}
	for place in order:
		if place >= ranking.size():
			continue
		var c := Repo.competitor(str(ranking[place]))
		var col := UI.vbox(4)
		col.alignment = BoxContainer.ALIGNMENT_END
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if place == 0:
			var crown := UI.icon("trophy", 30)
			crown.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			col.add_child(crown)
		var av := Avatar.make(c, 64 if place == 0 else 52, "alegria" if place == 0 else "neutro")
		av.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		col.add_child(av)
		var nl := UI.label(c.get("name", ""), 14, 900)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(nl)
		var block := PanelContainer.new()
		var sb := RB.box(colors[place], 10, 3, 0)
		sb.corner_radius_bottom_left = 0
		sb.corner_radius_bottom_right = 0
		sb.border_width_bottom = 0
		block.add_theme_stylebox_override("panel", sb)
		block.custom_minimum_size = Vector2(0, RB.px(heights[place]))
		var num := UI.title("%dº" % (place + 1), 30)
		num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		num.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		block.add_child(num)
		col.add_child(block)
		h.add_child(col)
	var wrap := UI.vbox(0)
	wrap.add_child(h)
	var floor_line := ColorRect.new()
	floor_line.color = RB.INK
	floor_line.custom_minimum_size.y = RB.px(3)
	wrap.add_child(floor_line)
	if ranking.size() > 3:
		var rest := UI.hbox(10)
		rest.alignment = BoxContainer.ALIGNMENT_CENTER
		for i in range(3, ranking.size()):
			var c2 := Repo.competitor(str(ranking[i]))
			var cell := UI.vbox(0)
			var a := Avatar.make(c2, 32, "ko" if i == ranking.size() - 1 else "neutro")
			a.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			cell.add_child(a)
			var l := UI.label("%dº" % (i + 1), 13, 800, RB.LILAS, false)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.add_child(l)
			rest.add_child(cell)
		wrap.add_child(UI.spacer(8))
		wrap.add_child(rest)
	return wrap


static func _mmss(t: float) -> String:
	var n := int(t)
	return "%d:%02d" % [n / 60, n % 60]
