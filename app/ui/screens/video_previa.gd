extends Screen
## Studio step 4, Vídeo: the preview as it will be exported, a scrubber with the eliminations
## marked to find the moment, +-5 s buttons, and "Sortear outra" / "Achar a melhor" next to the
## match number. Coming from the Simulação, steps 1-3 show as done and a note says what came along.

var preview: MatchPreview
var scrub: Widgets.Scrub
var play_btn: Button
var speed_btn: Button
var time_l: Label
var end_l: Label
var seed_l: Label


func build() -> void:
	set_top("Novo episódio", "close", [UI.mode_badge("studio")])
	set_steps(4, 3)
	if params.get("seed"):
		Flow.draft["seed"] = int(params["seed"])
	if params.get("from_sim", false) and not Flow.draft.get("sim_note_closed", false):
		body.add_child(_sim_note())

	preview = MatchPreview.new()
	preview.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var vh := get_viewport_rect().size.y / RB.S
	var ph := clampf(vh - 470.0, 240.0, 420.0)
	preview.custom_minimum_size = Vector2(RB.px(ph * 9.0 / 16.0 + 12), RB.px(ph + 16))
	body.add_child(preview)
	preview.setup(Flow.config())
	preview.set_playing(true)

	var tl := UI.vbox(2)
	scrub = Widgets.Scrub.new()
	scrub.total = preview.total_seconds
	scrub.markers = preview.markers
	scrub.seek.connect(func(t): preview.seek(t))
	tl.add_child(scrub)
	var times := UI.hbox(8)
	time_l = UI.label("0:00", 13, 800, RB.INK, false)
	times.add_child(time_l)
	var legend := UI.label("bolinhas vermelhas = eliminações" if Flow.draft["mode_id"] == "last_standing" else "bolinhas: vermelho = fora, amarelo = pódio", 13, 700, RB.LILAS, false)
	legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	times.add_child(legend)
	end_l = UI.label(_mmss(preview.total_seconds), 13, 800, RB.INK, false)
	times.add_child(end_l)
	tl.add_child(times)
	body.add_child(tl)

	var ctr := UI.hbox(16)
	ctr.alignment = BoxContainer.ALIGNMENT_CENTER
	ctr.add_child(UI.icon_button("rew", "Voltar 5 segundos", func(): preview.seek(preview.seconds() - 5)))
	play_btn = UI.icon_button("pause", "Pausar", _toggle_play, RB.GEMA, 60)
	ctr.add_child(play_btn)
	ctr.add_child(UI.icon_button("fwd", "Avançar 5 segundos", func(): preview.seek(preview.seconds() + 5)))
	speed_btn = UI.button("1×", "", "", 44)
	speed_btn.custom_minimum_size.x = RB.px(52)
	speed_btn.tooltip_text = "Velocidade da prévia"
	speed_btn.pressed.connect(_toggle_speed)
	ctr.add_child(speed_btn)
	body.add_child(ctr)

	var row := UI.chip_flow(8)
	seed_l = UI.label("Partida nº %d" % int(Flow.draft["seed"]), 15, 900, RB.INK, false)
	seed_l.custom_minimum_size.y = RB.px(44)
	seed_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(seed_l)
	var other := UI.button("Sortear outra", "Chip", "shuffle", 44)
	other.pressed.connect(_reroll)
	row.add_child(other)
	var best := UI.button("Achar a melhor", "Chip", "sparkle", 44)
	best.pressed.connect(func(): Nav.go("achar_melhor"))
	row.add_child(best)
	body.add_child(row)

	var visual := UI.secondary("Visual", func(): Nav.go("video_visual"), "wand")
	set_bottom([visual, UI.primary("Exportar vídeo", _export, "download")])


func _sim_note() -> Control:
	var p := PanelContainer.new()
	var sb := RB.with_margins(RB.flat(RB.CEU_CLARO, 16), 14, 10)
	sb.border_color = RB.INK
	sb.set_border_width_all(RB.pxi(2.5))
	p.add_theme_stylebox_override("panel", sb)
	var h := UI.hbox(10)
	h.add_child(UI.icon("eye", 20))
	var v := UI.vbox(2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UI.label("Partida trazida da Simulação", 15, 900))
	v.add_child(UI.label("Elenco, modo, arena e a partida nº %d já estão aqui. Toque numa etapa para mudar." % int(Flow.draft["seed"]), 13, 700))
	h.add_child(v)
	var close := UI.icon_button("close", "Fechar aviso", Callable(), RB.CEU_CLARO, 44)
	close.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	close.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	close.pressed.connect(func():
		Flow.draft["sim_note_closed"] = true
		p.queue_free())
	h.add_child(close)
	p.add_child(h)
	return p


func _process(_delta: float) -> void:
	if preview == null:
		return
	var t := preview.seconds()
	scrub.set_value(t)
	time_l.text = _mmss(t)
	var playing := preview.is_playing()
	play_btn.icon = Icons.get_icon("pause" if playing else "play", 30, RB.INK, 2.6)
	play_btn.tooltip_text = "Pausar" if playing else "Tocar"


func _toggle_play() -> void:
	preview.set_playing(not preview.is_playing())


func _toggle_speed() -> void:
	var s := 2.0 if speed_btn.text == "1×" else 1.0
	preview.set_speed(s)
	speed_btn.text = "%d×" % int(s)


func _reroll() -> void:
	Flow.draft["seed"] = Flow.random_seed()
	Nav.replace("video_previa", params)


func _export() -> void:
	Flow.remember_choices()
	Nav.go("exportando")


static func _mmss(t: float) -> String:
	var n := int(t)
	return "%d:%02d" % [n / 60, n % 60]
