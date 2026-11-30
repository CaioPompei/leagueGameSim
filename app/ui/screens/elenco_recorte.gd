extends Screen
## Recortar foto: turns a photo into a round face for a competitor. Drag to centre and pinch (or
## mouse wheel) to zoom; the buttons under the photo do the same for anyone who can't or won't use
## gestures. The crop is saved as a 256 px round PNG under user://rebulico/photos/ and stored on
## the competitor being edited as "photo".
##
## Background removal (shown in the caderno as "Fundo removido no aparelho") needs an on-device
## segmentation model and is out of scope here: the photo is only cropped to a circle.
## params: {key: the elenco_editar key whose pending edits get the photo}

const OUT_SIZE := 256

var _view: CropView
var _use: Button
var _face_on := true
var _dialog: FileDialog


func background() -> Color:
	return RB.INK


func build() -> void:
	var t := set_top("Recortar foto", "close", [UI.secondary("Trocar foto", _pick, "image")])
	t.label_settings.font_color = RB.ALGODAO
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.AREIA, 24, 3, 0, RB.BRANCO), 0, 0))
	_view = CropView.new()
	_view.custom_minimum_size.y = RB.px(340)
	_view.picked.connect(_pick)
	frame.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	frame.add_child(_view)
	body.add_child(frame)
	var help := UI.label("Arraste para centralizar e use a pinça para zoom, ou os botões abaixo.", 14, 700, RB.ALGODAO)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(help)
	var row := UI.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(UI.icon_button("minus", "Diminuir o zoom", func(): _view.zoom_by(1.0 / 1.15)))
	row.add_child(UI.icon_button("move", "Centralizar", func(): _view.center()))
	row.add_child(UI.icon_button("plus", "Aumentar o zoom", func(): _view.zoom_by(1.15)))
	row.add_child(UI.icon_button("rotr", "Girar 90 graus", func(): _view.rotate_quarter()))
	body.add_child(row)
	var pending: Dictionary = Flow.draft.get("_editing", {}).get("c", {})
	_face_on = bool(pending.get("photo_face", true))
	var tg := UI.toggle_row("Desenhar olhos e boca por cima", "Ligado, a foto ganha as 6 expressões", _face_on, func(on): _face_on = on)
	body.add_child(UI.card(tg, false, 14))
	_use = UI.primary("Usar este rosto", _apply)
	_use.disabled = true
	set_bottom([_use], "")
	var existing := str(pending.get("photo_source", ""))
	if existing != "" and FileAccess.file_exists(existing):
		_load(existing)


func _pick() -> void:
	if _dialog == null:
		_dialog = FileDialog.new()
		_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_dialog.use_native_dialog = true
		_dialog.title = "Escolher foto"
		_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Fotos"])
		_dialog.file_selected.connect(_load)
		add_child(_dialog)
	_dialog.popup_centered_ratio(0.8)


func _load(path: String) -> void:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		toast("Não deu para abrir essa foto. Tente outra.")
		return
	if maxi(img.get_width(), img.get_height()) > 2048:
		var k := 2048.0 / maxi(img.get_width(), img.get_height())
		img.resize(int(img.get_width() * k), int(img.get_height() * k), Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGBA8)
	_view.set_image(img)
	_view.set_meta("source", path)
	_use.disabled = false


func _apply() -> void:
	var out := _view.render(OUT_SIZE)
	if out == null:
		return
	var dir := "user://rebulico/photos/"
	DirAccess.make_dir_recursive_absolute(dir)
	var key := str(params.get("key", "new")).validate_filename()
	var path := "%s%s-%d.png" % [dir, key, Time.get_ticks_msec()]
	if out.save_png(path) != OK:
		toast("Não deu para salvar a foto. Veja o espaço livre.")
		return
	var editing: Dictionary = Flow.draft.get("_editing", {})
	if not editing.is_empty():
		editing["c"]["photo"] = path
		editing["c"]["photo_face"] = _face_on
		editing["c"]["photo_source"] = str(_view.get_meta("source", ""))
	Nav.back()


## The photo under a round guide. Outside the circle is dimmed; drag pans, wheel / pinch zooms.
class CropView extends Control:
	signal picked
	var tex: Texture2D
	var img: Image
	var offset := Vector2.ZERO
	var zoom := 1.0
	var rot := 0.0
	var _dragging := false

	func _init() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP

	func set_image(i: Image) -> void:
		img = i
		tex = ImageTexture.create_from_image(i)
		center()

	func center() -> void:
		offset = Vector2.ZERO
		zoom = 1.0
		queue_redraw()

	func zoom_by(k: float) -> void:
		zoom = clampf(zoom * k, 0.5, 6.0)
		queue_redraw()

	func rotate_quarter() -> void:
		rot = fmod(rot + PI / 2, TAU)
		queue_redraw()

	func _radius() -> float:
		return minf(size.x, size.y) * 0.38

	## Scale that makes the shorter side of the photo fill the guide circle at zoom 1.
	func _base() -> float:
		if img == null:
			return 1.0
		return _radius() * 2.0 / minf(img.get_width(), img.get_height())

	func _gui_input(e: InputEvent) -> void:
		if tex == null:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				picked.emit()
			elif e is InputEventScreenTouch and e.pressed:
				picked.emit()
			return
		if e is InputEventMouseButton:
			if e.button_index == MOUSE_BUTTON_LEFT:
				_dragging = e.pressed
			elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_UP:
				zoom_by(1.08)
			elif e.pressed and e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				zoom_by(1.0 / 1.08)
		elif e is InputEventMouseMotion and _dragging:
			offset += e.relative
			queue_redraw()
		elif e is InputEventScreenDrag:
			offset += e.relative
			queue_redraw()
		elif e is InputEventMagnifyGesture:
			zoom_by(e.factor)
		elif e is InputEventPanGesture:
			offset -= e.delta * 8.0
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := _radius()
		if tex == null:
			draw_rect(Rect2(Vector2.ZERO, size), Color("#4A6B5C"))
			var ic := Icons.get_icon("image", 56, RB.ALGODAO, 2.2)
			draw_texture(ic, c - ic.get_size() * 0.5 - Vector2(0, RB.px(16)))
			var f := RB.text_font(900)
			var fs := RB.pxi(16)
			var txt := "Toque para escolher uma foto"
			var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(f, Vector2(c.x - w * 0.5, c.y + RB.px(44)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RB.ALGODAO)
		else:
			var s := _base() * zoom
			draw_set_transform(c + offset, rot, Vector2(s, s))
			draw_texture(tex, -Vector2(img.get_width(), img.get_height()) * 0.5)
			draw_set_transform(Vector2.ZERO)
			# dim everything outside the circle with one very wide ring
			var far := size.length()
			draw_arc(c, (r + far) * 0.5, 0, TAU, 96, Color(RB.INK, 0.55), far - r, true)
		draw_arc(c, r + RB.px(5), 0, TAU, 96, Color(RB.MENTA, 0.9), RB.px(8), true)
		var n := 36
		for i in n:
			var a0 := TAU * i / n
			draw_arc(c, r, a0, a0 + TAU / n * 0.55, 6, RB.BRANCO, RB.px(3), true)

	## The circle as a size x size RGBA image with a soft round edge.
	func render(out_size: int) -> Image:
		if img == null:
			return null
		var out := Image.create(out_size, out_size, false, Image.FORMAT_RGBA8)
		var r := _radius()
		var s := _base() * zoom
		var half := out_size * 0.5
		var iw := img.get_width()
		var ih := img.get_height()
		for y in out_size:
			for x in out_size:
				var d := Vector2(x + 0.5 - half, y + 0.5 - half)
				var dist := d.length() / half
				if dist > 1.0:
					continue
				var p := d / half * r            # view space, relative to the circle centre
				var q := (p - offset).rotated(-rot) / s + Vector2(iw, ih) * 0.5
				var col := Color(0, 0, 0, 0)
				if q.x >= 0 and q.y >= 0 and q.x < iw and q.y < ih:
					col = img.get_pixel(int(q.x), int(q.y))
				col.a *= clampf((1.0 - dist) * half, 0.0, 1.0)
				out.set_pixel(x, y, col)
		return out
