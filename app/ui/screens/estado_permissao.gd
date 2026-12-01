extends Screen
## Permissão negada (galeria): explains why it matters, teaches the 3 steps and offers sharing
## without the gallery. params: path (the exported file, optional)

const STEPS := ["Toque em Abrir ajustes", "Permissões › Fotos e vídeos", "Escolha Permitir"]


func build() -> void:
	set_top("Vídeo pronto", "close")
	body.add_child(UI.spacer(30))
	body.add_child(BiblioParts.tile("image", RB.MENTA, 120, "lock"))
	var t := UI.title("Sem acesso à galeria", 26)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(t)
	var l := UI.label("O vídeo está salvo dentro do app. Para ele aparecer na galeria, o Rebuliço precisa poder salvar fotos e vídeos.", 15, 700, RB.LILAS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(l)
	var fill := Control.new()
	fill.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(fill)
	var steps := UI.vbox(12)
	for i in STEPS.size():
		var h := UI.hbox(12)
		var n := PanelContainer.new()
		var sb := RB.flat(RB.GEMA, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2.5))
		n.add_theme_stylebox_override("panel", sb)
		n.custom_minimum_size = Vector2(RB.px(30), RB.px(30))
		var nl := UI.label(str(i + 1), 14, 900, RB.INK, false)
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		n.add_child(nl)
		h.add_child(n)
		var sl := UI.label(STEPS[i], 15, 800)
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.add_child(sl)
		steps.add_child(h)
	body.add_child(UI.card(steps))
	body.add_child(UI.secondary("Compartilhar direto, sem galeria", _share, "share"))
	set_bottom([UI.primary("Abrir ajustes do celular", _open_settings, "gear")])


func _path() -> String:
	var p := str(params.get("path", ""))
	if p == "":
		p = ProjectSettings.globalize_path("user://exports")
	return p


func _share() -> void:
	if OS.get_name() == "Android" or OS.get_name() == "iOS":
		toast("O compartilhamento direto chega na próxima versão.")
	else:
		OS.shell_show_in_file_manager(_path())


func _open_settings() -> void:
	if OS.get_name() == "Android":
		OS.request_permissions()
	else:
		toast("No computador o vídeo já fica na pasta do app.")
