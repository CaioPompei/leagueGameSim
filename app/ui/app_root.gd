extends Control
## Root of the app (main scene). Hosts the screen stack and opens the splash.
##
## Dev flags (after "--"):
##   --screen=<name>          open one screen directly (e.g. --screen=arena_escolher)
##   --shots=<dir> --screens=a,b,c   save a PNG of each screen and quit (used for the caderno check)


func _ready() -> void:
	theme = RB.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = RB.ALGODAO
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	Nav.attach(self)
	get_tree().set_auto_accept_quit(true)
	get_tree().quit_on_go_back = false
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("shots"):
		_shots(args["shots"], str(args.get("screens", "inicio")).split(","))
	elif args.has("screen"):
		Nav.reset("inicio")
		if args["screen"] != "inicio":
			Nav.go(args["screen"])
	else:
		Nav.reset("abertura")


func _shots(dir: String, names: PackedStringArray) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for n in names:
		var parts := n.split(":")
		var params := {}
		for i in range(1, parts.size()):
			var kv := parts[i].split("=")
			params[kv[0]] = kv[1] if kv.size() > 1 else true
		Nav.reset("inicio")
		if parts[0] != "inicio":
			Nav.go(parts[0], params)
		for i in 8:
			await get_tree().process_frame
		if Nav.current and Nav.current.has_method("shot_ready"):
			await Nav.current.shot_ready()
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s.png" % [dir, n.replace(":", "_").replace("=", "-")])
		print("SHOT ", n)
	get_tree().quit()
