extends Control
## Main menu: pick a mode, how many competitors, shapes and seed. Built in code so the
## layout stays readable in diffs.

var _mode_buttons := {}
var _count_label: Label
var _count_slider: HSlider
var _shapes_check: CheckButton
var _seed_edit: LineEdit
var _status: Label


func _ready() -> void:
	theme = Game.make_theme()
	var bg := ColorRect.new()
	bg.color = Color("#1b1a27")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 70)
	margin.add_theme_constant_override("margin_top", 140)
	margin.add_theme_constant_override("margin_bottom", 90)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 34)
	margin.add_child(col)

	col.add_child(_label("LEAGUE GAME SIM", 84, Color("#f5b70a"), 12))
	col.add_child(_label(tr("Pick a game, hit play and cheer"), 36, Color("#c9c6e0"), 0))
	col.add_child(_spacer(20))

	col.add_child(_label(tr("Game mode"), 34, Color("#8f8bb0"), 0, HORIZONTAL_ALIGNMENT_LEFT))
	var group := ButtonGroup.new()
	for id in Content.MODE_ORDER:
		var preset: Dictionary = Content.MODES[id]
		var b := Button.new()
		b.toggle_mode = true
		b.button_group = group
		b.text = "%s\n%s" % [tr(preset["title"]), tr(preset["subtitle"])]
		b.add_theme_font_size_override("font_size", 38)
		b.custom_minimum_size = Vector2(0, 150)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.button_pressed = id == Game.mode_id
		b.pressed.connect(func(): Game.mode_id = id)
		_mode_buttons[id] = b
		col.add_child(b)

	col.add_child(_spacer(10))
	_count_label = _label("", 34, Color("#8f8bb0"), 0, HORIZONTAL_ALIGNMENT_LEFT)
	col.add_child(_count_label)
	_count_slider = HSlider.new()
	_count_slider.min_value = 2
	_count_slider.max_value = Content.ROSTER.size()
	_count_slider.step = 1
	_count_slider.value = Game.count
	_count_slider.custom_minimum_size = Vector2(0, 70)
	_count_slider.value_changed.connect(_on_count_changed)
	col.add_child(_count_slider)
	_on_count_changed(Game.count)

	_shapes_check = CheckButton.new()
	_shapes_check.text = tr("Mixed shapes (circle, square, triangle)")
	_shapes_check.add_theme_font_size_override("font_size", 34)
	_shapes_check.button_pressed = Game.varied_shapes
	_shapes_check.toggled.connect(func(on): Game.varied_shapes = on)
	col.add_child(_shapes_check)

	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 20)
	var seed_lbl := _label(tr("Seed"), 34, Color("#8f8bb0"), 0, HORIZONTAL_ALIGNMENT_LEFT)
	seed_row.add_child(seed_lbl)
	_seed_edit = LineEdit.new()
	_seed_edit.text = str(Game.random_seed())
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_seed_edit.add_theme_font_size_override("font_size", 40)
	seed_row.add_child(_seed_edit)
	var dice := Button.new()
	dice.text = tr("Random")
	dice.pressed.connect(func(): _seed_edit.text = str(Game.random_seed()))
	seed_row.add_child(dice)
	col.add_child(seed_row)

	col.add_child(_spacer(10))
	var play := Button.new()
	play.text = tr("PLAY")
	play.add_theme_font_size_override("font_size", 56)
	play.custom_minimum_size = Vector2(0, 130)
	var play_style := StyleBoxFlat.new()
	play_style.bg_color = Color("#30a46c")
	play_style.set_corner_radius_all(26)
	play.add_theme_stylebox_override("normal", play_style)
	play.add_theme_stylebox_override("hover", play_style)
	play.pressed.connect(_on_play)
	col.add_child(play)

	var best := Button.new()
	best.text = tr("Find the most exciting match")
	best.custom_minimum_size = Vector2(0, 110)
	best.pressed.connect(_on_best)
	col.add_child(best)

	var bench := Button.new()
	bench.text = tr("Video export benchmark (60 s)")
	bench.add_theme_font_size_override("font_size", 30)
	bench.pressed.connect(_on_bench)
	col.add_child(bench)

	_status = _label("", 30, Color("#c9c6e0"), 0)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)

	if not Game.extension_available():
		_status.text = tr("The ArenaSim extension is not loaded. Build the extension/ folder (see the README).")
		play.disabled = true
		best.disabled = true
		bench.disabled = true


func _on_count_changed(v: float) -> void:
	Game.count = int(v)
	_count_label.text = tr("Competitors: %d") % Game.count


func _read_seed() -> int:
	var s := _seed_edit.text.strip_edges()
	return int(s) if s.is_valid_int() else Game.random_seed()


func _on_play() -> void:
	Game.match_seed = _read_seed()
	Game.make_config()
	get_tree().change_scene_to_file("res://scenes/match.tscn")


func _on_bench() -> void:
	# Renders a fixed 60 s clip of the selected match and reports how long it took.
	Game.match_seed = _read_seed()
	Game.make_config()
	Game.export_benchmark = true
	Game.export_input = 0
	get_tree().change_scene_to_file("res://scenes/export.tscn")


func _on_best() -> void:
	_status.text = tr("Simulating 20 matches…")
	await get_tree().process_frame
	await get_tree().process_frame
	var base := _read_seed()
	Game.match_seed = base
	var cfg := Game.make_config()
	var sim = Game.new_sim()
	var ranked: Array = sim.rank_seeds(cfg, base, 20)
	if ranked.is_empty():
		_status.text = tr("Could not run the simulation.")
		return
	var top: Dictionary = ranked[0]
	Game.match_seed = int(top["seed"])
	_seed_edit.text = str(Game.match_seed)
	Game.make_config()
	get_tree().change_scene_to_file("res://scenes/match.tscn")


func _label(text: String, size: int, color: Color, outline: int, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	var ls := LabelSettings.new()
	ls.font_size = size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = Color(0, 0, 0, 0.6)
	l.label_settings = ls
	return l


func _spacer(h: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c
