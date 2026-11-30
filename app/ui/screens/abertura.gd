extends Screen
## Abertura: short splash (<= 1.5 s) with a status line in text, Berinjela background.

const STARS := 60


func background() -> Color:
	return RB.INK


func build() -> void:
	header.visible = false
	var sky := Control.new()
	sky.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pts := []
	for i in STARS:
		pts.append([Vector2(rng.randf(), rng.randf()), rng.randf_range(1.0, 2.6)])
	sky.draw.connect(func():
		for p in pts:
			sky.draw_circle(p[0] * sky.size, p[1], Color(1, 1, 1, 0.6)))
	add_child(sky)
	move_child(sky, 1)
	body.alignment = BoxContainer.ALIGNMENT_CENTER
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size.y = get_viewport_rect().size.y * 0.8
	body.add_child(UI.spacer(140))
	var logo := Widgets.Logo.new()
	logo.custom_minimum_size = Vector2(RB.px(330), RB.px(150))
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	body.add_child(logo)
	var tag := UI.title("Monte. Simule. Poste.", 22, RB.GEMA)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(tag)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(fill)
	var status := UI.label("Aquecendo o elenco…", 15, 800, RB.ALGODAO)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bottom_box := UI.vbox(10)
	var dots := UI.hbox(8)
	dots.alignment = BoxContainer.ALIGNMENT_CENTER
	for c in [RB.TOMATE, RB.GEMA, RB.CEU]:
		var d := ColorRect.new()
		d.color = c
		d.custom_minimum_size = Vector2(RB.px(10), RB.px(10))
		dots.add_child(d)
	bottom_box.add_child(dots)
	bottom_box.add_child(status)
	bottom.add_child(_pad(bottom_box, 16, 36))
	get_tree().create_timer(1.2).timeout.connect(func():
		if Nav.current == self:
			Nav.reset("inicio" if Repo.stats.get("onboarded", false) else "boas_vindas"))
