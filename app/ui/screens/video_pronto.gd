extends Screen
## Vídeo pronto: already saved to the gallery before asking anything. Destination shortcuts and a
## ready caption to copy. "Fazer o ep. N" reuses roster, mode and arena.

var video: Dictionary


func build() -> void:
	set_top("Vídeo pronto", "close")
	video = {}
	for v in Repo.videos():
		if v["id"] == params.get("video_id", ""):
			video = v
	if video.is_empty():
		video = {"title": Flow.draft["visual"].get("title", ""), "episode": Flow.draft["visual"].get("episode", 1),
			"arena_id": Flow.draft["arena_id"], "mode_id": Flow.draft["mode_id"], "path": "", "gallery": ""}

	var stage := Control.new()
	stage.custom_minimum_size.y = RB.px(290)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var dots := []
	for i in 14:
		dots.append([Vector2(rng.randf(), rng.randf()), [RB.TOMATE, RB.GEMA, RB.CEU, RB.FOLHA, Color("#FF7AC6")][i % 5]])
	stage.draw.connect(func():
		for d in dots:
			var p: Vector2 = d[0] * stage.size
			stage.draw_circle(p, RB.px(5), d[1])
			stage.draw_arc(p, RB.px(5), 0, TAU, 12, RB.INK, RB.px(1.5), true))
	var phone := PanelContainer.new()
	phone.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.INK, 22, 3, 4), 6, 6))
	phone.custom_minimum_size = Vector2(RB.px(150), RB.px(270))
	phone.rotation = deg_to_rad(-4)
	var th := ArenaThumb.make(Repo.arena(video.get("arena_id", "")), 250)
	phone.add_child(th)
	var play := UI.icon_button("play", "Assistir o vídeo", _open_video, RB.GEMA, 60)
	play.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	th.add_child(play)
	stage.add_child(phone)
	stage.resized.connect(func(): phone.position = Vector2((stage.size.x - phone.size.x) * 0.5, RB.px(10)))
	body.add_child(stage)

	var t := UI.title("Episódio %d pronto!" % int(video.get("episode", 1)), 30)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var saved := UI.hbox(6)
	saved.alignment = BoxContainer.ALIGNMENT_CENTER
	saved.add_child(UI.icon("check", 16, RB.FOLHA))
	var where := "Salvo na galeria, em Filmes › Rebuliço" if str(video.get("gallery", "")) != "" else "Salvo no app, em Biblioteca › Vídeos"
	saved.add_child(UI.label(where, 14, 800, RB.INK, false))
	body.add_child(saved)

	var dest := UI.hbox(10)
	for d in [["Reels", "camera"], ["TikTok", "music"], ["Shorts", "film"], ["Mais", "more"]]:
		var v := UI.vbox(4)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		var ic := UI.icon(d[1], 22)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(ic)
		var l := UI.label(d[0], 13, 900)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
		var card := UI.tap_card(v, RB.BRANCO, _share.bind(d[0]), "Postar no %s" % d[0], 16, 3, 8, 2.5)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = RB.px(72)
		dest.add_child(card)
	body.add_child(dest)

	body.add_child(UI.label("Legenda sugerida", 14, 800))
	var cap := UI.hbox(10)
	var e := LineEdit.new()
	e.text = _caption()
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.custom_minimum_size.y = RB.px(48)
	e.tooltip_text = "Legenda sugerida"
	cap.add_child(e)
	var copy := UI.button("Copiar", "", "copy", 48)
	copy.pressed.connect(func():
		DisplayServer.clipboard_set(e.text)
		toast("Legenda copiada"))
	cap.add_child(copy)
	body.add_child(cap)

	var next_ep := int(Repo.stats.get("episode", video.get("episode", 1))) + 1
	set_bottom([UI.secondary("Fazer o ep. %d" % next_ep, func(): Flow.next_episode()),
		UI.primary("Compartilhar", _share.bind(""), "share")])


func _caption() -> String:
	var m := Repo.mode(video.get("mode_id", "race"))
	return "%s, ep. %d: %s #rebulico #%s" % [video.get("title", ""), int(video.get("episode", 1)),
		m["tagline"].to_lower().trim_suffix("."), m["name"].to_lower().replace(" ", "").replace("/", "")]


func _open_video() -> void:
	var p: String = str(video.get("path", ""))
	if p != "" and FileAccess.file_exists(p):
		OS.shell_open(p)
	else:
		toast("O arquivo do vídeo não está neste aparelho.")


## Android: the system share sheet with the video from the gallery and the caption (also copied,
## since some apps ignore shared text). Elsewhere, or if that fails: copy the caption and show
## where the file is, so posting takes one step in the other app.
func _share(app: String) -> void:
	DisplayServer.clipboard_set(_caption())
	var p: String = str(video.get("path", ""))
	if Share.video(str(video.get("gallery", "")), _caption()):
		toast("Legenda copiada. Escolha o app para postar.")
		return
	if OS.get_name() == "Android":
		toast("Legenda copiada. Abra o %s e escolha o vídeo na galeria." % (app if app != "" else "app"))
	elif p != "" and FileAccess.file_exists(p):
		OS.shell_show_in_file_manager(p)
		toast("Legenda copiada e pasta do vídeo aberta.")
	else:
		toast("Legenda copiada.")
