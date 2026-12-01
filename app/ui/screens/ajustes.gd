extends Screen
## Ajustes: grouped by subject with plain labels. Storage shows what takes space and offers the
## clean-up right there. Everything is saved as soon as it changes.

const QUALITIES := [["1080p60", "1080p · 60 qps"], ["720p30", "720p · 30 qps"]]

var _storage_box: VBoxContainer


func build() -> void:
	var top := UI.hbox()
	top.custom_minimum_size.y = RB.px(60)
	var t := UI.title("Ajustes", 30)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(t)
	header.add_child(top)
	body.add_theme_constant_override("separation", RB.pxi(6))
	var s := Repo.settings

	_group("Geral", true)
	body.add_child(_nav_row("globe", "Idioma", "Português (Brasil)", func(): toast("Por enquanto o Rebuliço fala só português.")))

	_group("Áudio")
	body.add_child(_percent_slider("Música", float(s.get("music", 0.7)), "music"))
	body.add_child(_percent_slider("Efeitos", float(s.get("sfx", 0.85)), "sfx"))
	body.add_child(UI.toggle_row("Vibrar nos impactos", "", bool(s.get("vibrate", true)), func(on): Repo.set_setting("vibrate", on)))

	_group("Vídeo")
	var qrow := _nav_row("film", "Qualidade padrão", _quality_label(), Callable())
	var qb: Button = qrow.get_meta("button")
	var qval: Label = qrow.get_meta("value")
	qb.pressed.connect(func():
		var cur := str(Repo.settings.get("quality", "1080p60"))
		Repo.set_setting("quality", "720p30" if cur == "1080p60" else "1080p60")
		qval.text = _quality_label())
	body.add_child(qrow)
	body.add_child(UI.toggle_row("Legendas dos eventos", "Ajuda quem assiste sem som", bool(s.get("captions", true)), func(on): Repo.set_setting("captions", on)))
	body.add_child(UI.toggle_row("Manter a tela ligada ao exportar", "", bool(s.get("keep_awake", true)), func(on): Repo.set_setting("keep_awake", on)))

	_group("Armazenamento")
	_storage_box = UI.vbox(8)
	body.add_child(_storage_box)
	_refresh_storage()

	_group("Sobre")
	var ver := str(ProjectSettings.get_setting("application/config/version", ""))
	body.add_child(_nav_row("info", "Versão", ver if ver != "" else "0.9.0", Callable(), false))
	var dev := UI.button("Ferramentas de desenvolvimento", "TextLink")
	dev.tooltip_text = "Abre o menu antigo com o teste de exportação"
	dev.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	dev.add_theme_font_size_override("font_size", RB.pxi(13))
	dev.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	body.add_child(dev)
	set_tabs("ajustes")
	if str(params.get("section", "")) == "armazenamento":
		await get_tree().process_frame
		await get_tree().process_frame
		scroll.ensure_control_visible(_storage_box)


func _group(text: String, first := false) -> void:
	if not first:
		var line := ColorRect.new()
		line.color = RB.LINHA
		line.custom_minimum_size.y = RB.px(2)
		body.add_child(UI.spacer(4))
		body.add_child(line)
	body.add_child(UI.spacer(4))
	body.add_child(UI.label(text, 13, 900, RB.LILAS))


## Row with icon, label, value and chevron. The whole row is one button.
func _nav_row(icon_name: String, text: String, value: String, cb: Callable, chevron := true) -> Control:
	var b := Button.new()
	b.theme_type_variation = "Ghost"
	b.custom_minimum_size.y = RB.px(48)
	b.tooltip_text = "%s: %s" % [text, value]
	var h := UI.hbox(12)
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(UI.icon(icon_name, 20))
	var l := UI.label(text, 15, 900, RB.INK, false)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	var v := UI.label(value, 14, 700, RB.LILAS, false)
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(v)
	if chevron:
		h.add_child(UI.icon("chev", 18))
	b.add_child(h)
	if cb.is_valid():
		b.pressed.connect(cb)
	if not chevron and not cb.is_valid():
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_default_cursor_shape = Control.CURSOR_ARROW
	b.set_meta("button", b)
	b.set_meta("value", v)
	return b


func _percent_slider(text: String, value: float, key: String) -> Control:
	return UI.slider_row(text, value, "", "", func(x): return "%d%%" % int(round(x * 100)),
		func(x): Repo.set_setting(key, snappedf(x, 0.01)))


func _quality_label() -> String:
	var cur := str(Repo.settings.get("quality", "1080p60"))
	for q in QUALITIES:
		if q[0] == cur:
			return q[1]
	return QUALITIES[0][1]


# ------------------------------------------------------------------ storage
func _file_size(path: String) -> int:
	if path == "" or not FileAccess.file_exists(path):
		return 0
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f else 0


func _exports_bytes() -> int:
	var total := 0
	var d := DirAccess.open("user://exports")
	if d == null:
		return 0
	for f in d.get_files():
		if f.get_extension() == "mp4":
			total += _file_size("user://exports".path_join(f))
	return total


func _drafts() -> Array:
	return Repo.videos().filter(func(v): return v.get("status", "") == "draft")


func _refresh_storage() -> void:
	for c in _storage_box.get_children():
		c.queue_free()
	var drafts_b := 0
	for v in _drafts():
		drafts_b += _file_size(str(v.get("path", "")))
	var videos_b := maxi(0, _exports_bytes() - drafts_b)
	var used := videos_b + drafts_b
	var free := -1
	var root := DirAccess.open("user://")
	if root:
		free = int(root.get_space_left())
	var h := UI.hbox(8)
	var ul := UI.label("%s usados" % BiblioParts.mb(used), 15, 900, RB.INK, false)
	ul.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ul)
	if free > 0:
		h.add_child(UI.label("%s livres" % BiblioParts.mb(free), 14, 700, RB.LILAS, false))
	_storage_box.add_child(h)
	var bar := Widgets.Bar.new()
	var cap := float(used + maxi(free, 0)) if free > 0 else maxf(used, 1.0)
	bar.value = videos_b / cap
	bar.value2 = drafts_b / cap
	bar.color = RB.TOMATE
	bar.color2 = RB.GEMA
	_storage_box.add_child(bar)
	var legend := UI.hbox(14)
	legend.add_child(_legend(RB.TOMATE, "Vídeos %s" % BiblioParts.mb(videos_b)))
	legend.add_child(_legend(RB.GEMA, "Rascunhos %s" % BiblioParts.mb(drafts_b)))
	_storage_box.add_child(legend)
	var n := _drafts().size()
	var clean := UI.button("Limpar rascunhos (%s)" % BiblioParts.mb(drafts_b), "", "trash", 48)
	clean.disabled = n == 0
	if n == 0:
		clean.text = "Nenhum rascunho para limpar"
	clean.pressed.connect(_clean_drafts)
	_storage_box.add_child(clean)


func _legend(c: Color, text: String) -> Control:
	var h := UI.hbox(6)
	var sw := ColorRect.new()
	sw.color = c
	sw.custom_minimum_size = Vector2(RB.px(12), RB.px(12))
	sw.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(sw)
	h.add_child(UI.label(text, 13, 800, RB.INK, false))
	return h


## Removes every draft at once; the toast's Desfazer puts them all back. Files stay on disk until
## the toast is gone, so undo really restores them.
func _clean_drafts() -> void:
	var tokens := []
	var paths := []
	for v in _drafts():
		paths.append(str(v.get("path", "")))
		tokens.append(Repo.delete_video(v["id"]))
	var state := {"undone": false}
	_refresh_storage()
	toast("%d %s apagado%s" % [tokens.size(), "rascunho" if tokens.size() == 1 else "rascunhos", "" if tokens.size() == 1 else "s"], "Desfazer", func():
		state["undone"] = true
		for i in range(tokens.size() - 1, -1, -1):
			Repo.undo_delete_video(tokens[i])
		if is_inside_tree():
			_refresh_storage())
	get_tree().create_timer(6.5).timeout.connect(func():
		if state["undone"]:
			return
		for p in paths:
			if p != "" and FileAccess.file_exists(p):
				DirAccess.remove_absolute(p))
