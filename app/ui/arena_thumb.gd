class_name ArenaThumb
extends Control
## Miniature of an arena drawn from its data (floor, walls, bumpers, spinners, start and finish
## lines, shrinking platform), so built-in and player-made arenas preview the same way.

var arena: Dictionary = {}:
	set(v):
		arena = v
		queue_redraw()
var roster: Array = []   # optional competitor dicts drawn as dots at the start
var faded := false
var radius_px := 14.0


static func make(a: Dictionary, h := 120.0) -> ArenaThumb:
	var t := ArenaThumb.new()
	t.arena = a
	t.custom_minimum_size = Vector2(0, RB.px(h))
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.clip_contents = true
	return t


func _draw() -> void:
	if arena.is_empty():
		return
	var def: Dictionary = arena.get("arena", {})
	var aw: float = def.get("width", 9.0)
	var ah: float = def.get("height", 16.0)
	var floor_col := Color(arena.get("floor", "#BDF2D5"))
	draw_rect(Rect2(Vector2.ZERO, size), floor_col)
	# fit the arena (portrait) into the box, cropping to the middle band when the box is wide
	var sc := maxf(size.x / aw, size.y / ah)
	if size.x / size.y < aw / ah:
		sc = size.y / ah
	var off := (size - Vector2(aw, ah) * sc) * 0.5
	var P := func(x: float, y: float) -> Vector2: return off + Vector2(x, y) * sc
	var ink := RB.INK
	var lw := maxf(1.5, RB.px(1.6))
	var walls: bool = def.get("walls", true)
	if walls:
		var track := Rect2(P.call(0.35, 0.2), Vector2(aw - 0.7, ah - 0.4) * sc)
		var sb := RB.flat(RB.ALGODAO, 10)
		sb.border_color = ink
		sb.set_border_width_all(int(lw))
		draw_style_box(sb, track)
	else:
		var c: Vector2 = P.call(aw * 0.5, ah * 0.5)
		var r := 4.0 * sc
		draw_circle(c, r, RB.GEMA)
		draw_arc(c, r, 0, TAU, 64, ink, lw, true)
		for i in 24:
			var a0 := TAU * i / 24.0
			draw_arc(c, r * 0.82, a0, a0 + TAU / 48.0, 4, RB.TOMATE, lw * 1.4, true)
		draw_circle(c, r * 0.3, Color(RB.ALGODAO, 0.7))
	var lines: Dictionary = arena.get("lines", {})
	if lines.has("finish_y"):
		var fy: float = lines["finish_y"]
		var cells := 14
		var cw := (aw - 0.9) / cells
		for i in cells:
			for row in 2:
				if (i + row) % 2 == 0:
					draw_rect(Rect2(P.call(0.45 + i * cw, fy - 0.25 + row * 0.25), Vector2(cw, 0.25) * sc), ink)
	if lines.has("start_y"):
		var sy: float = lines["start_y"]
		var x := 0.5
		while x < aw - 0.5:
			draw_line(P.call(x, sy), P.call(minf(x + 0.35, aw - 0.5), sy), ink, lw, true)
			x += 0.6
	for o in def.get("obstacles", []):
		match str(o.get("kind", "wall")):
			"bumper":
				var c: Vector2 = P.call(o["x"], o["y"])
				var r: float = float(o.get("radius", 0.4)) * sc
				draw_circle(c, r, Color("#FF7AC6"))
				draw_arc(c, r, 0, TAU, 32, ink, lw, true)
				draw_circle(c, r * 0.45, RB.BRANCO)
			"spinner":
				var c2: Vector2 = P.call(o["x"], o["y"])
				var w: float = float(o.get("w", 2.0)) * sc
				var h: float = maxf(float(o.get("h", 0.25)) * sc, 3.0)
				draw_set_transform(c2, deg_to_rad(-18), Vector2.ONE)
				draw_style_box(_bar(RB.CEU, ink, lw), Rect2(-w * 0.5, -h * 0.5, w, h))
				draw_set_transform(Vector2.ZERO)
				draw_circle(c2, h * 0.9, RB.TOMATE)
			_:
				var c3: Vector2 = P.call(o["x"], o["y"])
				var w3: float = float(o.get("w", 1.0)) * sc
				var h3: float = maxf(float(o.get("h", 0.2)) * sc, 3.0)
				draw_set_transform(c3, float(o.get("angle", 0.0)), Vector2.ONE)
				draw_style_box(_bar(ink, ink, 0), Rect2(-w3 * 0.5, -h3 * 0.5, w3, h3))
				draw_set_transform(Vector2.ZERO)
	if not roster.is_empty() and lines.has("start_y"):
		var n := roster.size()
		for i in n:
			var c4: Vector2 = P.call(lerpf(1.4, aw - 1.4, (i + 0.5) / n), float(lines["start_y"]) + 0.6)
			draw_circle(c4, 0.32 * sc, Color(roster[i].get("color", "#FFC531")))
			draw_arc(c4, 0.32 * sc, 0, TAU, 16, ink, lw * 0.8, true)
	if faded:
		draw_rect(Rect2(Vector2.ZERO, size), Color(RB.ALGODAO, 0.55))


func _bar(fill: Color, border: Color, bw: float) -> StyleBoxFlat:
	var sb := RB.flat(fill, 999)
	if bw > 0:
		sb.border_color = border
		sb.set_border_width_all(int(bw))
	return sb
