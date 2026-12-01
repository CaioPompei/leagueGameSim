extends Screen
## Erro, sem espaço: says what happened, that nothing was lost, and gives two ways out (free up
## space or export smaller). No blame, no error code.
## params: needed_mb, free_mb, episode, small_mb (720p estimate)


func build() -> void:
	set_top("Exportar", "back")
	var needed := int(params.get("needed_mb", 420))
	var free := int(params.get("free_mb", 180))
	var ep := int(params.get("episode", Flow.draft.get("visual", {}).get("episode", 1)))
	var small := int(params.get("small_mb", maxi(1, int(round(needed * 0.45)))))
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	body.add_child(UI.spacer(40))
	body.add_child(BiblioParts.tile("db", RB.GEMA_CLARA, 120))
	var t := UI.title("Falta espaço para gravar", 26)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var l := UI.label("O episódio %d precisa de %d MB e o celular tem %d MB livres. Nada foi perdido: a partida e o visual estão salvos." % [ep, needed, free], 15, 700, RB.LILAS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(l)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(fill)
	var v := UI.vbox(8)
	v.add_child(_bar_row("Precisa", needed, 1.0, RB.TOMATE))
	v.add_child(_bar_row("Livre agora", free, clampf(float(free) / maxf(needed, 1), 0, 1), RB.GEMA))
	body.add_child(UI.card(v))
	var smaller := UI.secondary("Exportar em 720p (precisa de %d MB)" % small, func():
		Repo.set_setting("quality", "720p30")
		Nav.replace("exportando"))
	body.add_child(smaller)
	set_bottom([UI.primary("Liberar espaço", func(): Nav.go("ajustes", {"section": "armazenamento"}), "trash")])


func _bar_row(text: String, mb: int, ratio: float, color: Color) -> Control:
	var v := UI.vbox(4)
	var h := UI.hbox()
	var l := UI.label(text, 14, 800, RB.INK, false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	h.add_child(UI.label("%d MB" % mb, 14, 800, RB.INK, false))
	v.add_child(h)
	var bar := Widgets.Bar.new()
	bar.value = ratio
	bar.color = color
	v.add_child(bar)
	return v
