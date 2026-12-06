extends Screen
## Create / edit a competitor: one screen, three tabs (Aparência, Atributos, Personalidade) under a
## live preview. Every change can be undone with the button at the top right; nothing asks
## "are you sure". params: {id: competitor id ("" = new), tab: aparencia | atributos | personalidade}
##
## Unsaved edits live in Flow.draft["_editing"] so a trip to the photo crop comes back intact.

const TABS := ["aparencia", "atributos", "personalidade"]
const TAB_LABELS := ["Aparência", "Atributos", "Personalidade"]
const FACES := ["neutro", "esforco", "susto", "alegria", "ko"]

var _c: Dictionary
var _key := ""
var _tab := "aparencia"
var _undo: Array = []
var _last_push := 0
var _undo_btn: Button
var _stage: Stage
var _content: VBoxContainer
var _sentence: Label


func build() -> void:
	var id := str(params.get("id", ""))
	_key = id if id != "" else "new"
	var pending: Dictionary = Flow.draft.get("_editing", {})
	_tab = str(params.get("tab", "aparencia"))
	if params.get("_resume", false) and pending.get("key", "") == _key:
		_c = pending["c"]
		params.erase("_resume")
	else:
		_c = Repo.competitor(id).duplicate(true) if id != "" else Repo.new_competitor()
		if _c.is_empty():
			_c = Repo.new_competitor()
	if not _tab in TABS:
		_tab = "aparencia"
	_store()

	_undo_btn = UI.icon_button("undo", "Desfazer a última mudança", _do_undo)
	_undo_btn.disabled = true
	set_top("Novo competidor" if id == "" else _c.get("name", ""), "back", [_undo_btn])
	header.add_child(UI.segmented(TAB_LABELS, TABS.find(_tab), func(i):
		_tab = TABS[i]
		_store()
		_build_tab()))

	var preview := PanelContainer.new()
	preview.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.MENTA, 18, 3, 4), 10, 8))
	var pv := UI.vbox(4)
	_stage = Stage.new()
	_stage.custom_minimum_size.y = RB.px(118)
	_stage.c = _c
	pv.add_child(_stage)
	var faces := UI.hbox(6)
	faces.alignment = BoxContainer.ALIGNMENT_CENTER
	for f in FACES:
		var b := Button.new()
		b.icon = Avatar.texture_for("circulo", "#FFC531", f, 34)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.add_theme_constant_override("icon_max_width", RB.pxi(40))
		_plain_icon(b)
		b.tooltip_text = "Testar a cara %s" % Avatar.EXPR_LABEL[f]
		b.custom_minimum_size = Vector2(RB.px(48), RB.px(44))
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var n := RB.flat(Color(RB.BRANCO, 0.0), 999)
		var p := RB.flat(Color(RB.BRANCO, 0.6), 999)
		for st in ["normal", "hover", "focus"]:
			b.add_theme_stylebox_override(st, n)
		b.add_theme_stylebox_override("pressed", p)
		b.pressed.connect(func(): _stage.show_face(f))
		faces.add_child(b)
	pv.add_child(faces)
	preview.add_child(pv)
	header.add_child(preview)

	_content = UI.vbox(14)
	body.add_child(_content)
	_build_tab()
	set_bottom([UI.primary("Salvar competidor", _save)])


func on_back() -> bool:
	Flow.draft.erase("_editing")
	return false


func _store() -> void:
	Flow.draft["_editing"] = {"key": _key, "c": _c}
	params["tab"] = _tab   # same dict as the stack entry, so coming back reopens this tab


func _open_crop() -> void:
	params["_resume"] = true
	Nav.go("elenco_recorte", {"key": _key})


# ------------------------------------------------------------------ undo
## Snapshot before a change. Slider drags push once per gesture (changes closer than 0.7 s merge).
func _push(merge := false) -> void:
	var now := Time.get_ticks_msec()
	if merge and now - _last_push < 700 and not _undo.is_empty():
		_last_push = now
		return
	_last_push = now
	_undo.append(_c.duplicate(true))
	if _undo.size() > 40:
		_undo.pop_front()
	_undo_btn.disabled = false


func _do_undo() -> void:
	if _undo.is_empty():
		return
	var prev: Dictionary = _undo.pop_back()
	_c.clear()
	_c.merge(prev, true)
	_undo_btn.disabled = _undo.is_empty()
	_last_push = 0
	_stage.queue_redraw()
	_stage.refresh()
	_build_tab()


# ------------------------------------------------------------------ tabs
func _build_tab() -> void:
	for ch in _content.get_children():
		ch.queue_free()
	_stage.running = _tab == "atributos"
	_stage.pill = "Correndo agora" if _tab == "atributos" else "Prévia ao vivo"
	_stage.queue_redraw()
	match _tab:
		"atributos":
			_build_attrs()
		"personalidade":
			_build_personality()
		_:
			_build_look()


func _build_look() -> void:
	var has_photo := str(_c.get("photo", "")) != ""
	_content.add_child(UI.segmented(["Forma", "Foto"], 1 if has_photo else 0, func(i):
		if i == 1:
			_open_crop()
		elif has_photo:
			_push()
			_c.erase("photo")
			_stage.refresh()
			_build_tab()))
	if has_photo:
		var row := UI.hbox(10)
		var l := UI.label("Usando a foto como rosto. A forma abaixo vale para a física.", 13, 700, RB.LILAS)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		row.add_child(UI.secondary("Trocar foto", _open_crop, "image"))
		_content.add_child(row)

	var shapes := UI.hbox(6)
	for s in Avatar.SHAPES:
		shapes.add_child(_shape_tile(s))
	_content.add_child(shapes)

	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", RB.pxi(10))
	grid.add_theme_constant_override("v_separation", RB.pxi(10))
	for sw in RB.SWATCHES:
		grid.add_child(_swatch(sw[0], sw[1]))
	_content.add_child(grid)

	var name_box := UI.vbox(4)
	name_box.add_child(UI.label("Nome", 14, 800))
	var row2 := UI.hbox(10)
	var e := LineEdit.new()
	e.text = _c.get("name", "")
	e.max_length = 24
	e.placeholder_text = "Dê um nome ao competidor"
	e.custom_minimum_size.y = RB.px(48)
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_font_override("font", RB.text_font(800))
	e.tooltip_text = "Nome"
	e.text_changed.connect(func(t):
		_push(true)
		_c["name"] = t
		_store())
	row2.add_child(e)
	row2.add_child(UI.icon_button("shuffle", "Sortear um nome", func():
		_push()
		_c["name"] = Repo.random_name()
		e.text = _c["name"]
		_store()))
	name_box.add_child(row2)
	name_box.add_child(UI.label("Aparece no elenco e nos balões.", 13, 700, RB.LILAS))
	_content.add_child(name_box)


func _shape_tile(s: String) -> Control:
	var on := str(_c.get("shape", "")) == s
	var b := Button.new()
	b.text = Avatar.SHAPE_LABEL[s]
	b.icon = Avatar.texture_for(s, "#C9BFD3" if not on else str(_c.get("color", "#FFC531")), "neutro", 34)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_constant_override("icon_max_width", RB.pxi(40))
	_plain_icon(b)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(RB.px(60), RB.px(76))
	b.tooltip_text = "Forma: %s" % Avatar.SHAPE_LABEL[s]
	b.add_theme_font_size_override("font_size", RB.pxi(12.5))
	b.add_theme_font_override("font", RB.text_font(800))
	b.add_theme_color_override("font_color", RB.INK)
	b.add_theme_color_override("font_hover_color", RB.INK)
	b.add_theme_color_override("font_pressed_color", RB.INK)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := RB.with_margins(RB.box(RB.GEMA_CLARA if on else RB.BRANCO, 14, 2.5, 3), 2, 4)
	var dn := RB.with_margins(RB.box(RB.GEMA_CLARA, 14, 2.5, 0), 2, 4)
	for st in ["normal", "hover", "focus"]:
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_stylebox_override("pressed", dn)
	b.pressed.connect(func():
		if on:
			return
		_push()
		_c["shape"] = s
		_store()
		_stage.refresh()
		_build_tab())
	return b


func _swatch(hex: String, name: String) -> Control:
	var on := str(_c.get("color", "")).to_upper() == hex.to_upper()
	var b := Button.new()
	b.tooltip_text = "Cor %s%s" % [name, " (escolhida)" if on else ""]
	b.custom_minimum_size = Vector2(RB.px(46), RB.px(46))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var sb := RB.flat(Color(hex), 999)
	sb.border_color = RB.INK
	sb.set_border_width_all(RB.pxi(4 if on else 2.5))
	if on:
		sb.expand_margin_left = RB.px(2)
		sb.expand_margin_right = RB.px(2)
		sb.expand_margin_top = RB.px(2)
		sb.expand_margin_bottom = RB.px(2)
		b.icon = Icons.get_icon("check", 20, RB.INK if Color(hex).get_luminance() > 0.35 else RB.BRANCO, 3.2)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_plain_icon(b)
	for st in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(func():
		if on:
			return
		_push()
		_c["color"] = hex
		_store()
		_stage.refresh()
		_build_tab())
	return b


## The theme tints button icons Berinjela; these icons carry their own colours.
static func _plain_icon(b: Button) -> void:
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color", "icon_hover_pressed_color", "icon_disabled_color"]:
		b.add_theme_color_override(c, Color.WHITE)


const ATTRS := [
	["speed", "Velocidade", "Lento", "Rápido", ["Lento", "Calmo", "Médio", "Rápido", "Foguete"]],
	["weight", "Peso", "Pena", "Bigorna", ["Pena", "Leve", "Médio", "Pesado", "Bigorna"]],
	["size", "Tamanho", "Mini", "Gigante", ["Mini", "Pequeno", "Médio", "Grande", "Gigante"]],
	["bounce", "Quique", "Pedra", "Bola", ["Pedra", "Firme", "Médio", "Quicador", "Bola"]],
]
const ADVANCED := [
	["friction", "Atrito", "Sabão", "Lixa", ["Sabão", "Liso", "Médio", "Áspero", "Lixa"]],
	["accel", "Arrancada", "Lerda", "Explosiva", ["Lerda", "Calma", "Média", "Forte", "Explosiva"]],
]

func _build_attrs() -> void:
	_content.add_child(_tab_title("Atributos", _random_attrs))
	if not _c.has("attrs"):
		_c["attrs"] = {}
	for a in ATTRS:
		_content.add_child(_attr_slider(_c["attrs"], a))
	var adv_box := UI.vbox(12)
	adv_box.visible = bool(_c.get("_adv_open", false))
	for a in ADVANCED:
		adv_box.add_child(_attr_slider(_c["attrs"], a))
	var row := UI.hbox(10)
	row.add_child(UI.icon("wand", 20, RB.INK))
	var tv := UI.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UI.label("Avançado", 15, 900))
	tv.add_child(UI.label("Atrito e arrancada", 13, 700, RB.LILAS))
	row.add_child(tv)
	var chev := UI.icon("chevd", 20, RB.INK)
	chev.pivot_offset = Vector2(RB.px(10), RB.px(10))
	chev.rotation = PI if adv_box.visible else 0.0
	row.add_child(chev)
	var flip := func():
		adv_box.visible = not adv_box.visible
		_c["_adv_open"] = adv_box.visible
		chev.rotation = PI if adv_box.visible else 0.0
	var toggle := UI.tap_card(row, RB.BRANCO, flip, "Mostrar ou esconder o avançado", 16, 0, 12, 2.5)
	_content.add_child(toggle)
	_content.add_child(adv_box)


func _attr_slider(store: Dictionary, a: Array) -> Control:
	var key: String = a[0]
	var words: Array = a[4]
	return UI.slider_row(a[1], float(store.get(key, 0.5)), a[2], a[3],
		func(v): return words[clampi(int(v * 5.0), 0, 4)],
		func(v):
			_push(true)
			store[key] = v
			_store()
			_stage.refresh())


func _random_attrs() -> void:
	_push()
	for a in ATTRS:
		_c["attrs"][a[0]] = snappedf(randf_range(0.1, 0.95), 0.01)
	_store()
	_stage.refresh()
	_build_tab()


const TRAITS := [
	["aggression", "Agressividade", ["Nenhuma", "Baixa", "Média", "Alta", "Total"]],
	["caution", "Cautela", ["Nenhuma", "Baixa", "Média", "Alta", "Total"]],
	["greed", "Ganância", ["Nenhuma", "Baixa", "Média", "Alta", "Total"]],
	["reaction", "Reação", ["Lenta", "Calma", "Média", "Rápida", "Relâmpago"]],
	["chaos", "Caos", ["Nenhum", "Um pouco", "Médio", "Bastante", "Total"]],
]

## Archetypes: the behaviour rules the engine applies (who it goes after, whom it protects...).
## Picking one also sets the sliders to its preset; the sliders then tune how strongly. "reaction"
## here is the UI's (1 = fast). Ids are the engine's (sim-core/src/social.cpp).
const ARCHETYPES := [
	["bully", "Valentão", "Caça o mais fraco e se exibe quando derruba alguém.", {"aggression": 0.85, "caution": 0.25, "reaction": 0.65, "chaos": 0.3}],
	["vengeful", "Vingativo", "Não ataca à toa, mas devolve todo empurrão.", {"aggression": 0.55, "caution": 0.4, "reaction": 0.7, "chaos": 0.2}],
	["opportunist", "Oportunista", "Ronda as brigas e ataca quem sai delas sem equilíbrio.", {"aggression": 0.45, "caution": 0.6, "reaction": 0.8, "chaos": 0.15}],
	["loyal", "Leal", "Adota um amigo e protege ele de tudo.", {"aggression": 0.35, "caution": 0.45, "reaction": 0.8, "chaos": 0.2}],
	["coward", "Covarde esperto", "Foge da confusão e dá o golpe baixo na borda.", {"aggression": 0.15, "caution": 0.9, "reaction": 0.75, "chaos": 0.2}],
	["chaotic", "Caótico", "Se mexe em rajadas e empurra quem estiver perto.", {"aggression": 0.5, "caution": 0.15, "reaction": 0.5, "chaos": 1.0}],
	["proud", "Orgulhoso", "Desafia o mais forte e para para fazer pose.", {"aggression": 0.6, "caution": 0.5, "reaction": 0.7, "chaos": 0.2}],
	["peacemaker", "Pacificador", "Se mete entre quem está brigando. Todos gostam dele.", {"aggression": 0.1, "caution": 0.5, "reaction": 0.7, "chaos": 0.2}],
]


func _build_personality() -> void:
	_content.add_child(_tab_title("Personalidade", _random_personality))
	if not _c.has("personality"):
		_c["personality"] = {}
	var pe: Dictionary = _c["personality"]
	_content.add_child(UI.label("Jeito de ser", 15, 900))
	var chips := UI.chip_flow(8)
	var current := str(_c.get("archetype", ""))
	for a in ARCHETYPES:
		var b := UI.button(a[1], "Chip", "check" if a[0] == current else "")
		b.toggle_mode = true
		b.button_pressed = a[0] == current
		b.tooltip_text = a[2]
		b.pressed.connect(_pick_archetype.bind(a))
		chips.add_child(b)
	var free := UI.button("Livre", "Chip", "check" if current == "" or not _known_archetype(current) else "")
	free.toggle_mode = true
	free.button_pressed = current == "" or not _known_archetype(current)
	free.tooltip_text = "Sem regras próprias: só os números abaixo."
	free.pressed.connect(func():
		_push()
		_c["archetype"] = ""
		_store()
		_build_tab())
	chips.add_child(free)
	_content.add_child(chips)
	for a in ARCHETYPES:
		if a[0] == current:
			_content.add_child(UI.label(a[2], 14, 700, RB.LILAS))
	for t in TRAITS:
		var key: String = t[0]
		var words: Array = t[2]
		_content.add_child(UI.slider_row(t[1], float(pe.get(key, 0.5)), "", "",
			func(v): return words[clampi(int(v * 5.0), 0, 4)],
			func(v):
				_push(true)
				pe[key] = v
				_store()
				_sentence.text = sentence(_c)))
	var row := UI.hbox(10)
	row.add_child(UI.icon("sparkle", 18, RB.INK))
	_sentence = UI.label(sentence(_c), 15, 800)
	_sentence.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_sentence)
	var card := UI.sand(row)
	card.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.AREIA, 16, 2.5, 0), 14, 12))
	_content.add_child(card)


func _random_personality() -> void:
	_push()
	for t in TRAITS:
		_c["personality"][t[0]] = snappedf(randf_range(0.05, 0.95), 0.01)
	_c["archetype"] = ARCHETYPES[randi() % ARCHETYPES.size()][0]
	_store()
	_build_tab()


func _pick_archetype(a: Array) -> void:
	_push()
	_c["archetype"] = a[0]
	if not _c.has("personality"):
		_c["personality"] = {}
	for k in a[3]:
		_c["personality"][k] = a[3][k]
	_store()
	_build_tab()


static func _known_archetype(id: String) -> bool:
	for a in ARCHETYPES:
		if a[0] == id:
			return true
	return false


## The combination in plain words ("vai empurrar muito e arriscar na borda").
static func sentence(c: Dictionary) -> String:
	var pe: Dictionary = c.get("personality", {})
	var ag := float(pe.get("aggression", 0.5))
	var ca := float(pe.get("caution", 0.5))
	var gr := float(pe.get("greed", 0.5))
	var re := float(pe.get("reaction", 0.5))
	var ch := float(pe.get("chaos", 0.3))
	var who := str(c.get("name", "")).strip_edges()
	if who == "":
		who = "Esse competidor"
	var a := "empurrar muito" if ag > 0.62 else ("fugir de briga" if ag < 0.35 else "empurrar quando der")
	var b := "arriscar na borda" if ca < 0.38 else ("ficar longe da borda" if ca > 0.65 else "cuidar da borda")
	var extra := ""
	if ch > 0.7:
		extra = " Ninguém sabe o que vem depois."
	elif gr > 0.7:
		extra = " Quer o primeiro lugar a qualquer custo."
	var good := "Corrida Maluca"
	if ag > 0.6 and ca < 0.5:
		good = "Último de Pé"
	elif re > 0.6 and ca > 0.55:
		good = "Sinal Vermelho/Verde"
	return "%s vai %s e %s.%s Bom para %s." % [who, a, b, extra, good]


func _tab_title(text: String, on_random: Callable) -> Control:
	var h := UI.hbox(10)
	var t := UI.title(text, 22)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var b := UI.button("Aleatório", "Chip", "shuffle")
	b.pressed.connect(on_random)
	h.add_child(b)
	return h


# ------------------------------------------------------------------ save
func _save() -> void:
	var name := str(_c.get("name", "")).strip_edges()
	if name == "":
		_c["name"] = Repo.random_name()
		toast("Ganhou o nome %s. Dá para trocar depois." % _c["name"])
	var was_new := str(_c.get("id", "")) == ""
	var clean := _c.duplicate(true)
	clean.erase("_adv_open")
	var id := Repo.save_competitor(clean)
	if was_new:
		var roster: Array = Flow.draft.get("roster", [])
		if roster.size() < 8 and not id in roster:
			roster.append(id)
			Flow.draft["roster"] = roster
	Flow.draft.erase("_editing")
	Nav.back()


## Live preview: the competitor bobbing on the mint panel. Size follows the Tamanho slider, the
## bob gets quicker with Velocidade, and on Atributos it runs side to side.
class Stage extends Control:
	var c: Dictionary
	var running := false
	var pill := "Prévia ao vivo"
	var face := ""
	var face_until := 0.0
	var t := 0.0
	var x := 0.0
	var dir := 1.0
	var _avatar: Avatar
	var _photo: Texture2D
	var _photo_path := ""

	func _ready() -> void:
		clip_contents = true
		_avatar = Avatar.new()
		_avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_avatar)
		refresh()

	func refresh() -> void:
		if _avatar == null:
			return
		_avatar.shape = str(c.get("shape", "circulo"))
		_avatar.color = str(c.get("color", "#FFC531"))
		var p := str(c.get("photo", ""))
		if p != _photo_path:
			_photo_path = p
			_photo = null
			if p != "" and FileAccess.file_exists(p):
				var img := Image.load_from_file(p)
				if img:
					_photo = ImageTexture.create_from_image(img)
		_avatar.visible = _photo == null
		queue_redraw()

	func show_face(f: String) -> void:
		face = f
		face_until = t + 1.6

	func _process(delta: float) -> void:
		if _avatar == null:
			return
		var at: Dictionary = c.get("attrs", {})
		var spd := float(at.get("speed", 0.5))
		var sz := lerpf(62.0, 104.0, float(at.get("size", 0.5)))
		t += delta * lerpf(2.0, 9.0, spd)
		var face_now := face if t < face_until else ("esforco" if running else "alegria")
		if _avatar.expr != face_now:
			_avatar.expr = face_now
		if int(sz) != int(_avatar.size_px):
			_avatar.size_px = sz
		var bounce := float(at.get("bounce", 0.5))
		var bob := absf(sin(t)) * RB.px(lerpf(3.0, 16.0, bounce))
		var w := RB.px(sz)
		var cx := size.x * 0.5
		if running:
			x += dir * delta * RB.px(lerpf(40.0, 260.0, spd))
			var lim := size.x * 0.5 - w * 0.5 - RB.px(8)
			if absf(x) > lim:
				x = clampf(x, -lim, lim)
				dir = -dir
		else:
			x = lerpf(x, 0.0, minf(1.0, delta * 6.0))
		_avatar.size = Vector2(w, w)
		_avatar.position = Vector2(cx + x - w * 0.5, size.y - w - RB.px(4) - bob)
		if _photo:
			queue_redraw()

	func _draw() -> void:
		var f := RB.text_font(800)
		var fs := RB.pxi(13)
		var tw := f.get_string_size(pill, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var r := Rect2(Vector2(RB.px(2), RB.px(2)), Vector2(tw + RB.px(40), RB.px(26)))
		var sb := RB.flat(RB.BRANCO, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2))
		draw_style_box(sb, r)
		var ic := Icons.get_icon("eye", 15, RB.INK)
		draw_texture(ic, r.position + Vector2(RB.px(10), (r.size.y - ic.get_size().y) * 0.5))
		draw_string(f, r.position + Vector2(RB.px(30), RB.px(18)), pill, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RB.INK)
		if _photo and _avatar:
			var w := _avatar.size.x * 0.82
			var c0 := _avatar.position + _avatar.size * 0.5
			draw_texture_rect(_photo, Rect2(c0 - Vector2(w, w) * 0.5, Vector2(w, w)), false)
			draw_arc(c0, w * 0.5, 0, TAU, 48, RB.INK, RB.px(3), true)
