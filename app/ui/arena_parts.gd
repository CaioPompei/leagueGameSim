class_name ArenaParts
extends RefCounted
## Pieces shared by the Arena step screens (Arena — escolher, Arena — editor).

const MODE_SHORT := {"race": "Corrida", "last_standing": "Último de Pé", "red_light": "Sinal V/V"}
const NEED_WORDS := {"finish": "linha de chegada", "platform": "plataforma que encolhe", "open": "pista sem hélices"}
const NEED_PIECE := {"finish": "Chegada", "platform": "Plataforma", "open": "pista sem hélices"}
const NEED_FIX := {"finish": "Pôr chegada", "platform": "Virar plataforma", "open": "Tirar hélices"}

## Palette of the editor: id, label, icon. Only what the sim can run.
const PIECES := [
	["wall", "Parede", "minus"],
	["bumper", "Rebatedor", "bolt"],
	["spinner", "Hélice", "rotr"],
	["finish", "Chegada", "flag"],
	["platform", "Plataforma", "dot"],
]
const PIECE_NAME := {"wall": "Parede", "bumper": "Rebatedor", "spinner": "Hélice"}

const GRID := 0.5          # snap step, metres
const ROT_STEP := 15.0     # degrees

static var _arrow_cache: Dictionary = {}


static func needs_sentence(mode_id: String) -> String:
	var words := []
	for n in Repo.mode(mode_id)["needs"]:
		words.append(NEED_WORDS.get(n, n))
	return "O modo pede " + " e ".join(words) + "." if not words.is_empty() else ""


## Chevron pointing up/down/left/right, for the nudge buttons (drag has a button too).
static func arrow(dir: String, size := 20.0) -> Texture2D:
	var key := "%s|%s" % [dir, size]
	if _arrow_cache.has(key):
		return _arrow_cache[key]
	var d: String = {"up": "M6 15l6-6 6 6", "down": "M6 9l6 6 6-6", "left": "M15 18l-6-6 6-6", "right": "M9 6l6 6-6 6"}[dir]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24"><path d="%s" fill="none" stroke="#241133" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/></svg>' % d
	var img := Image.new()
	img.load_svg_from_string(svg, size / 24.0 * RB.S)
	var tex := ImageTexture.create_from_image(img)
	_arrow_cache[key] = tex
	return tex


static func default_piece(kind: String, x: float, y: float) -> Dictionary:
	match kind:
		"bumper":
			return {"kind": "bumper", "x": x, "y": y, "radius": 0.45, "bounce": 0.72}
		"spinner":
			return {"kind": "spinner", "x": x, "y": y, "w": 2.6, "h": 0.25, "spin": 2.0, "angle": 0.0}
	return {"kind": "wall", "x": x, "y": y, "w": 2.0, "h": 0.3, "angle": 0.0}


## Same fit as ArenaThumb._draw, so taps land where the pieces are drawn.
static func fit(size: Vector2, aw: float, ah: float) -> Array:
	var sc := maxf(size.x / aw, size.y / ah)
	if size.x / size.y < aw / ah:
		sc = size.y / ah
	var off := (size - Vector2(aw, ah) * sc) * 0.5
	return [sc, off]


## Editor canvas: the arena drawn by ArenaThumb plus grid, selection and touch gestures.
## 1 finger: tap selects or places, drag moves. 2 fingers: rotate the selected piece.
class Canvas extends ArenaThumb:
	signal edit_began
	signal edited
	signal committed
	signal tapped_empty(pos: Vector2)
	signal selection_changed(index: int)

	var selected := -1
	var _touches := {}
	var _dragging := false
	var _drag_moved := false
	var _rot_start := 0.0
	var _rot_base := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true

	func obstacles() -> Array:
		return arena.get("arena", {}).get("obstacles", [])

	func _xf() -> Array:
		var def: Dictionary = arena.get("arena", {})
		return ArenaParts.fit(size, def.get("width", 9.0), def.get("height", 16.0))

	func to_world(p: Vector2) -> Vector2:
		var f := _xf()
		return (p - f[1]) / f[0]

	func to_screen(w: Vector2) -> Vector2:
		var f := _xf()
		return f[1] + w * f[0]

	func snap(w: Vector2) -> Vector2:
		var def: Dictionary = arena.get("arena", {})
		var g := ArenaParts.GRID
		var s := Vector2(round(w.x / g) * g, round(w.y / g) * g)
		return Vector2(clampf(s.x, 0.5, def.get("width", 9.0) - 0.5), clampf(s.y, 0.5, def.get("height", 16.0) - 0.5))

	func hit(w: Vector2) -> int:
		var obs := obstacles()
		for i in range(obs.size() - 1, -1, -1):
			var o: Dictionary = obs[i]
			var c := Vector2(o["x"], o["y"])
			if o.get("kind") == "bumper":
				if w.distance_to(c) <= float(o.get("radius", 0.4)) + 0.35:
					return i
			else:
				var lp := (w - c).rotated(-float(o.get("angle", 0.0)))
				if absf(lp.x) <= float(o.get("w", 1.0)) * 0.5 + 0.2 and absf(lp.y) <= float(o.get("h", 0.2)) * 0.5 + 0.4:
					return i
		return -1

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventScreenTouch:
			if e.pressed:
				_touches[e.index] = e.position
				if _touches.size() == 1:
					_one_down(e.position)
				elif _touches.size() == 2 and selected >= 0 and obstacles()[selected].get("kind") != "bumper":
					_dragging = false
					var pts: Array = _touches.values()
					_rot_start = (pts[1] - pts[0]).angle()
					_rot_base = float(obstacles()[selected].get("angle", 0.0))
					if not _drag_moved:
						edit_began.emit()
						_drag_moved = true
			else:
				_touches.erase(e.index)
				if _touches.is_empty():
					if _drag_moved:
						committed.emit()
					_dragging = false
					_drag_moved = false
			accept_event()
		elif e is InputEventScreenDrag:
			_touches[e.index] = e.position
			if _touches.size() >= 2 and selected >= 0 and obstacles()[selected].get("kind") != "bumper":
				var pts: Array = _touches.values()
				var delta: float = (pts[1] - pts[0]).angle() - _rot_start
				var step := deg_to_rad(ArenaParts.ROT_STEP)
				obstacles()[selected]["angle"] = round((_rot_base + delta) / step) * step
				edited.emit()
				queue_redraw()
			elif _dragging and selected >= 0:
				var w := snap(to_world(e.position))
				var o: Dictionary = obstacles()[selected]
				if Vector2(o["x"], o["y"]) != w:
					if not _drag_moved:
						edit_began.emit()
						_drag_moved = true
					o["x"] = w.x
					o["y"] = w.y
					edited.emit()
					queue_redraw()
			accept_event()

	func _one_down(p: Vector2) -> void:
		var w := to_world(p)
		var i := hit(w)
		if i >= 0:
			select(i)
			_dragging = true
		else:
			tapped_empty.emit(snap(w))

	func select(i: int) -> void:
		selected = i
		selection_changed.emit(i)
		queue_redraw()

	func _draw() -> void:
		super()
		var def: Dictionary = arena.get("arena", {})
		var aw: float = def.get("width", 9.0)
		var ah: float = def.get("height", 16.0)
		var dot := Color(RB.INK, 0.12)
		var y := 1.0
		while y < ah:
			var x := 1.0
			while x < aw:
				draw_circle(to_screen(Vector2(x, y)), RB.px(1.2), dot)
				x += 1.0
			y += 1.0
		if selected >= 0 and selected < obstacles().size():
			var o: Dictionary = obstacles()[selected]
			var c := to_screen(Vector2(o["x"], o["y"]))
			var f := _xf()
			var r: float
			if o.get("kind") == "bumper":
				r = (float(o.get("radius", 0.4)) + 0.3) * f[0]
			else:
				r = (float(o.get("w", 1.0)) * 0.5 + 0.25) * f[0]
			var n := 28
			for k in n:
				var a0 := TAU * k / n
				draw_arc(c, r, a0, a0 + TAU / n * 0.55, 4, RB.TOMATE, RB.px(2.2), true)
			var hp := c + Vector2(cos(-PI / 4.0), sin(-PI / 4.0)) * r
			draw_circle(hp, RB.px(6), RB.TOMATE)
			draw_arc(hp, RB.px(6), 0, TAU, 16, RB.INK, RB.px(1.6), true)
