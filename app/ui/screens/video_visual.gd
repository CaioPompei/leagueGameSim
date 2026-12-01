extends Screen
## Visual do vídeo: fields with smart defaults (the episode number goes up by itself), music, and
## the video options. The watermark is shown locked with the reason in text instead of hidden.

const MUSIC := [
	{"name": "Palco 124 (combina com tudo)", "file": "res://audio/music/music_base.wav"},
	{"name": "Palco 124, versão tensa", "file": "res://audio/music/music_tension.wav"},
	{"name": "Sem música", "file": ""},
]

var _player: AudioStreamPlayer
var _music_l: Label
var _play_btn: Button


func build() -> void:
	set_top("Visual do vídeo", "back")
	var v: Dictionary = Flow.draft["visual"]
	var top := UI.hbox(14)
	var pv := MatchPreview.new()
	pv.custom_minimum_size = Vector2(RB.px(118), RB.px(206))
	pv.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top.add_child(pv)
	pv.setup(Flow.config())
	pv.set_playing(true)
	var fields := UI.vbox(10)
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fields.add_child(UI.field("Título", v.get("title", ""), "", func(t): v["title"] = t, 28))
	fields.add_child(UI.field("Subtítulo", v.get("subtitle", ""), "", func(t): v["subtitle"] = t, 32))
	var season := UI.field("Temporada", str(v.get("season", 1)), "", func(t):
		if t.is_valid_int():
			v["season"] = int(t)
			Repo.stats["season"] = int(t), 3)
	(season.get_child(1) as LineEdit).virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	fields.add_child(season)
	top.add_child(fields)
	body.add_child(top)
	body.add_child(UI.label("Este será o episódio %d. O episódio sobe sozinho a cada exportação." % int(v.get("episode", 1)), 13, 700, RB.LILAS))

	var mh := UI.hbox(10)
	mh.add_child(UI.icon("music", 22))
	var mv := UI.vbox(0)
	mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mv.add_child(UI.label("Música", 13, 700, RB.LILAS))
	_music_l = UI.label("", 15, 900)
	mv.add_child(_music_l)
	mh.add_child(mv)
	_play_btn = UI.icon_button("play", "Ouvir a música", _toggle_music)
	mh.add_child(_play_btn)
	mh.add_child(UI.icon_button("chev", "Próxima música", _next_music))
	body.add_child(UI.card(mh, false, 12))
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_show_music()

	body.add_child(UI.toggle_row("Balões de fala", "Desligado por padrão: as reações aparecem no rosto e na voz", v.get("bubbles", false), func(on): v["bubbles"] = on))
	body.add_child(UI.toggle_row("Câmera lenta nos lances", "Eliminações e chegada a 0,5×", v.get("slowmo", true), func(on): v["slowmo"] = on))
	body.add_child(UI.toggle_row("Zoom automático", "", v.get("zoom", true), func(on): v["zoom"] = on))
	body.add_child(UI.toggle_row("Marca d’água", "No grátis ela fica no canto. O Pro remove.", true, func(_on): pass, true, "o Pro remove"))
	set_bottom([UI.primary("Exportar vídeo", func():
		_player.stop()
		Flow.remember_choices()
		Nav.go("exportando"), "download")])


func _show_music() -> void:
	var idx := int(Flow.draft["visual"].get("music", 0)) % MUSIC.size()
	_music_l.text = MUSIC[idx]["name"]
	_play_btn.disabled = MUSIC[idx]["file"] == ""


func _next_music() -> void:
	var v: Dictionary = Flow.draft["visual"]
	v["music"] = (int(v.get("music", 0)) + 1) % MUSIC.size()
	var was := _player.playing
	_player.stop()
	_show_music()
	if was:
		_toggle_music()


func _toggle_music() -> void:
	if _player.playing:
		_player.stop()
		_play_btn.icon = Icons.get_icon("play", 22, RB.INK)
		return
	var f: String = MUSIC[int(Flow.draft["visual"].get("music", 0)) % MUSIC.size()]["file"]
	if f == "" or not ResourceLoader.exists(f):
		toast("Esta música ainda não está no app.")
		return
	_player.stream = load(f)
	_player.play()
	_play_btn.icon = Icons.get_icon("pause", 22, RB.INK)
