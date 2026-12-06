extends Node
## Autoload "Game": what the player picked in the menu, shared between scenes.

var mode_id := "race"
var count := 6
var varied_shapes := false
var match_seed := 1
var config: Dictionary = {}
var export_benchmark := false   # next export renders a fixed 60 s clip and reports timings
var export_input := 0           # VideoEncoder input: 0 auto (GPU surface, else CPU), 1 surface, 2 buffer
var quit_after_export := false
var use_cast := false           # dev: play the app's own cast (Repo) instead of the test roster


func _ready() -> void:
	UiSound.install(self)
	# Dev shortcut: godot --path app res://scenes/match.tscn -- --mode=last_standing --seed=7 --count=8
	for arg in OS.get_cmdline_user_args():
		var kv := arg.trim_prefix("--").split("=")
		if kv.size() != 2:
			continue
		match kv[0]:
			"mode": mode_id = kv[1]
			"seed": match_seed = int(kv[1])
			"count": count = int(kv[1])
			"shapes": varied_shapes = kv[1] == "1"
			# godot --path app res://scenes/export.tscn -- --mode=race --seed=7 --bench=1 --quit=1
			"bench": export_benchmark = kv[1] == "1"
			"input": export_input = {"auto": 0, "surface": 1, "buffer": 2}.get(kv[1], 0)
			"quit": quit_after_export = kv[1] == "1"
			# godot --path app res://scenes/export.tscn -- --cast=1 --mode=last_standing --seed=7 --count=8
			"cast": use_cast = kv[1] == "1"


func extension_available() -> bool:
	return ClassDB.class_exists("ArenaSim")


func new_sim() -> RefCounted:
	if not extension_available():
		return null
	return ClassDB.instantiate("ArenaSim")


## Hardware MP4 encoder from the GDExtension, or null when the extension is missing.
## is_supported() is false off Android; the exporter then uses ffmpeg if it finds one.
func new_encoder() -> RefCounted:
	if not ClassDB.class_exists("VideoEncoder"):
		return null
	return ClassDB.instantiate("VideoEncoder")


func make_config() -> Dictionary:
	if use_cast:
		var ids := []
		for c in Repo.competitors().slice(0, count):
			ids.append(c["id"])
		config = Repo.build_config(ids, mode_id, {}, "", match_seed)
		return config
	config = Content.build_config(mode_id, count, match_seed, varied_shapes)
	return config


func random_seed() -> int:
	return randi_range(1, 999_999)


func make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 40
	var btn := StyleBoxFlat.new()
	btn.bg_color = Color("#2b2a3d")
	btn.set_corner_radius_all(22)
	btn.content_margin_left = 28
	btn.content_margin_right = 28
	btn.content_margin_top = 18
	btn.content_margin_bottom = 18
	var hover := btn.duplicate()
	hover.bg_color = Color("#3a3954")
	var pressed := btn.duplicate()
	pressed.bg_color = Color("#f5b70a")
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color("#1b1a27"))
	t.set_color("font_hover_pressed_color", "Button", Color("#1b1a27"))
	t.set_color("font_color", "Label", Color.WHITE)
	return t
