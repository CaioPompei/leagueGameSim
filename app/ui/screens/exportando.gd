extends Screen
## Exportando: honest about leaving the app (recording pauses in the background and picks up when
## you come back), "Manter a tela ligada" on by default, progress with text for screen readers.
## Hosts the existing exporter (scripts/export.gd) off screen and draws its own progress.

const ExportScript := preload("res://scripts/export.gd")

var exporter: Control
var ring: Widgets.Ring
var frames_l: Label
var _cfg: Dictionary
var _failed := false


func build() -> void:
	_cfg = Flow.push_to_game()
	var v: Dictionary = Flow.draft["visual"]
	var t := UI.title("Gravando o episódio %d" % int(v.get("episode", 1)), 28)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(UI.spacer(16))
	header.add_child(t)
	var q: String = Repo.settings.get("quality", "1080p60")
	var meta := UI.label("%s · %s" % [v.get("title", ""), "1080×1920 · 60 qps" if q == "1080p60" else "720×1280 · 30 qps"], 15, 700, RB.LILAS)
	meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_child(meta)

	ring = Widgets.Ring.new()
	ring.custom_minimum_size = Vector2(RB.px(240), RB.px(240))
	ring.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ring.caption = "preparando…"
	body.add_child(UI.spacer(10))
	body.add_child(ring)
	frames_l = UI.label("", 13, 800, RB.LILAS)
	frames_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(frames_l)
	var note := UI.hbox(10)
	note.add_child(UI.icon("info", 18))
	var nl := UI.label("Deixe o app aberto. Se você sair, o celular pausa a gravação; ela continua de onde parou quando você voltar.", 14, 800)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note.add_child(nl)
	var np := PanelContainer.new()
	var sb := RB.with_margins(RB.flat(RB.AREIA, 16), 14, 12)
	sb.border_color = RB.INK
	sb.set_border_width_all(RB.pxi(2))
	np.add_theme_stylebox_override("panel", sb)
	np.add_child(note)
	body.add_child(np)
	var keep: bool = Repo.settings.get("keep_awake", true)
	DisplayServer.screen_set_keep_on(keep)
	body.add_child(UI.toggle_row("Manter a tela ligada", "", keep, func(on):
		Repo.set_setting("keep_awake", on)
		DisplayServer.screen_set_keep_on(on)))
	set_bottom([UI.secondary("Cancelar exportação", _cancel, "close")])

	exporter = ExportScript.new()
	exporter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	exporter.finished.connect(_on_finished)
	add_child(exporter)
	move_child(exporter, 0)


func _process(_delta: float) -> void:
	if exporter == null or _failed:
		return
	var total: int = exporter.total_frames
	var f: int = exporter.frame
	if total > 0:
		ring.value = float(f) / total
		var left := 0.0
		var el: float = (Time.get_ticks_usec() - exporter.t_start) / 1_000_000.0
		if f > 0:
			left = el / f * (total - f)
		ring.caption = "faltam ~%d s" % int(ceil(left)) if f > 0 else "começando…"
		ring.queue_redraw()
		frames_l.text = "Quadro %s de %s · com som" % [_thousands(f), _thousands(total)]
		ring.tooltip_text = "%d%% exportado" % int(ring.value * 100)


func _cancel() -> void:
	if exporter and exporter.running:
		exporter.cancelled = true
	else:
		Nav.back()


func _on_finished(report: Dictionary) -> void:
	DisplayServer.screen_set_keep_on(false)
	if report.get("ok", false):
		_save(report)
		return
	var err: String = str(report.get("error", ""))
	if err == "Cancelled" or exporter.cancelled:
		Nav.back()
		return
	_failed = true
	if "space" in err.to_lower() or "ENOSPC" in err:
		var secs := float(_cfg["mode"].get("max_seconds", 60))
		Nav.replace("estado_erro", {"needed_mb": int(secs * 12.0 / 8.0) + 20, "free_mb": 0, "episode": Flow.draft["visual"].get("episode", 1)})
		return
	_show_failure(err)


func _show_failure(err: String) -> void:
	for c in body.get_children():
		c.queue_free()
	body.add_child(UI.spacer(30))
	var t := UI.title("Não deu para gravar", 26)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var l := UI.label("Nada foi perdido: a partida e o visual continuam salvos. Detalhe técnico: %s" % err, 15, 700, RB.LILAS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(l)
	set_bottom([UI.secondary("Voltar", func(): Nav.back()), UI.primary("Tentar de novo", func(): Nav.replace("exportando"))])


func _save(report: Dictionary) -> void:
	var v: Dictionary = Flow.draft["visual"]
	var video := Repo.add_video({
		"title": v.get("title", ""), "subtitle": v.get("subtitle", ""), "season": v.get("season", 1),
		"episode": v.get("episode", 1), "mode_id": Flow.draft["mode_id"], "arena_id": Flow.draft["arena_id"],
		"roster": Flow.draft["roster"], "seed": Flow.draft["seed"], "params": Flow.draft["params"],
		"seconds": report.get("video_seconds", 0), "status": "exported", "path": report.get("file", ""),
		"gallery": report.get("gallery_file", ""),
	})
	Repo.stats["episode"] = int(v.get("episode", 1))
	for id in Flow.draft["roster"]:
		var c := Repo.competitor(id)
		if not c.is_empty():
			c["uses"] = int(c.get("uses", 0)) + 1
			Repo.save_competitor(c)
	Repo.save()
	Nav.replace("video_pronto", {"video_id": video["id"]})


func on_back() -> bool:
	_cancel()
	return true


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "." + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return s + out


func shot_ready() -> void:
	await get_tree().create_timer(3.0).timeout
