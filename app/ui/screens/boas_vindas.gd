extends Screen
## Boas-vindas (first use): one screen, two doors of the same size. Picking one is the action;
## "Pular" stays visible at the top.


func build() -> void:
	var top := UI.hbox()
	top.custom_minimum_size.y = RB.px(56)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(fill)
	var skip := UI.button("Pular", "Ghost")
	skip.pressed.connect(_done.bind("inicio"))
	top.add_child(skip)
	header.add_child(top)

	var hero := PanelContainer.new()
	hero.add_theme_stylebox_override("panel", RB.box(RB.INK, 24, 3, 4))
	hero.custom_minimum_size.y = RB.px(150)
	var thumb := ArenaThumb.make(Repo.arena("ringue-encolhe"), 150)
	thumb.clip_contents = true
	hero.add_child(thumb)
	var faces := UI.avatar_row(["ze-quina", "trapezio", "biscoito", "pacoca"], 40, 26)
	faces.alignment = BoxContainer.ALIGNMENT_CENTER
	faces.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	thumb.add_child(faces)
	faces.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	body.add_child(hero)
	body.add_child(UI.title("Dois jeitos de brincar", 26))
	body.add_child(UI.door_card("Assistir uma partida", "Escolha o modo e veja. Sem configurar nada.", "play", RB.CEU, _done.bind("simulacao_escolher")))
	body.add_child(UI.door_card("Criar um vídeo", "4 etapas até o MP4 9:16 para postar.", "film", RB.TOMATE, _done.bind("studio"),
		UI.pills(["1 Elenco", "2 Modo", "3 Arena", "4 Vídeo"])))
	var note := UI.label("Dá para começar assistindo e levar a partida para o Studio depois.", 14, 700, RB.LILAS)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(note)


func _done(where: String) -> void:
	Repo.stats["onboarded"] = true
	Repo.save()
	Nav.reset("inicio")
	if where == "studio":
		Flow.start_studio()
	elif where != "inicio":
		Nav.go(where)
