extends Screen
## Início: two big cards in thumb reach (blue = Simulação, tomato = Studio), the player's videos,
## the Pro banner and the tab bar.


func build() -> void:
	var top := UI.hbox(10)
	top.custom_minimum_size.y = RB.px(60)
	var logo := UI.title("Rebuliço", 30, RB.TOMATE, 4.0)
	logo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	logo.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(logo)
	top.add_child(UI.icon_button("search", "Buscar na biblioteca", func(): Nav.tab("biblioteca")))
	header.add_child(top)

	body.add_child(UI.door_card("Assistir uma partida", "Modo, elenco e arena sugeridos. 1 toque.", "play", RB.CEU,
		func(): Nav.go("simulacao_escolher")))
	body.add_child(UI.door_card("Criar um vídeo", "Monte o episódio e exporte em 9:16.", "film", RB.TOMATE,
		func(): Flow.start_studio()))

	body.add_child(section("Seus vídeos", "Ver todos", func(): Nav.reset("biblioteca", {"tab": "videos"})))
	var vids := Repo.videos()
	if vids.is_empty():
		var empty := UI.vbox(6)
		empty.add_child(UI.label("Nenhum vídeo ainda", 15, 900))
		empty.add_child(UI.label("Os episódios que você exportar aparecem aqui, prontos para postar de novo.", 14, 700, RB.LILAS))
		body.add_child(UI.sand(empty))
	else:
		var sc := ScrollContainer.new()
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size.y = RB.px(250)
		var row := UI.hbox(12)
		for v in vids.slice(0, 8):
			row.add_child(_video_card(v))
		sc.add_child(row)
		body.add_child(sc)

	var pro := UI.hbox(10)
	pro.add_child(UI.icon("star", 20))
	var pl := UI.label("Sem marca d’água e 4K com o Pro", 14, 800)
	pl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pro.add_child(pl)
	var see := UI.button("Ver planos", "TextLink")
	see.pressed.connect(func(): Nav.go("pro"))
	pro.add_child(see)
	body.add_child(UI.sand(pro, 12))
	set_tabs("inicio")


func _video_card(v: Dictionary) -> Control:
	var b := Button.new()
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size = Vector2(RB.px(128), RB.px(240))
	b.tooltip_text = v.get("title", "")
	b.pressed.connect(func(): Nav.go("video_pronto", {"video_id": v["id"], "from_library": true}))
	var col := UI.vbox(4)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", RB.box(RB.BRANCO, 16, 3, 3))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb := ArenaThumb.make(Repo.arena(v.get("arena_id", "")), 150)
	frame.add_child(thumb)
	col.add_child(frame)
	var t := UI.label(v.get("title", ""), 15, 900)
	t.max_lines_visible = 2
	col.add_child(t)
	var m := Repo.mode(v.get("mode_id", "race"))
	col.add_child(UI.label("%s · %s" % [m["name"], _dur(v.get("seconds", 0))], 13, 700, RB.LILAS))
	var st := UI.hbox(6)
	var exported: bool = v.get("status", "") == "exported"
	var dot := UI.icon("dot", 12, RB.FOLHA if exported else RB.LARANJA)
	st.add_child(dot)
	st.add_child(UI.label("Exportado" if exported else "Rascunho", 13, 800, RB.INK, false))
	col.add_child(st)
	b.add_child(col)
	return b


static func _dur(s) -> String:
	var n := int(s)
	return "%d:%02d" % [n / 60, n % 60]
