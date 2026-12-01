class_name Widgets
extends RefCounted
## Small custom-drawn controls of the Rebuliço kit.


## On/off switch (caderno "Toggle"): green with a check when on, sand when off, a lock when the
## option is shown but not available on this plan.
class Switch extends Button:
	var locked := false

	func _init() -> void:
		toggle_mode = true
		flat = true
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size = Vector2(RB.px(52), RB.px(44))
		toggled.connect(func(_on): queue_redraw())
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _draw() -> void:
		var w := RB.px(52)
		var h := RB.px(32)
		var r := Rect2(Vector2(size.x - w, (size.y - h) * 0.5), Vector2(w, h))
		var on := button_pressed
		var bg := RB.FOLHA if on else RB.AREIA
		if locked:
			bg = bg.lerp(RB.ALGODAO, 0.35)
		var sb := RB.flat(bg, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2.5))
		draw_style_box(sb, r)
		var kr := RB.px(11)
		var kx := r.end.x - RB.px(16) if on else r.position.x + RB.px(16)
		var kc := Vector2(kx, r.get_center().y)
		draw_circle(kc, kr, RB.BRANCO)
		draw_arc(kc, kr, 0, TAU, 32, RB.INK, RB.px(2.2), true)
		if on:
			var ic := Icons.get_icon("check", 14, RB.INK, 3.0)
			draw_texture(ic, kc - ic.get_size() * 0.5)
		if locked:
			var lk := Icons.get_icon("lock", 16, RB.LILAS)
			draw_texture(lk, Vector2(r.position.x - RB.px(26), r.get_center().y - lk.get_size().y * 0.5))


## One dot of the step bar: done (green + check), current (tomato + bold number) or pending
## (dashed outline + number).
class StepDot extends Control:
	var number := 1
	var state := "pending"  # done | current | pending

	func _init() -> void:
		custom_minimum_size = Vector2(RB.px(30), RB.px(30))
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		var r := RB.px(14)
		var f := RB.text_font(900)
		var fs := RB.pxi(13)
		match state:
			"done":
				draw_circle(c, r, RB.FOLHA)
				draw_arc(c, r, 0, TAU, 40, RB.INK, RB.px(2.5), true)
				var ic := Icons.get_icon("check", 16, RB.INK, 3.0)
				draw_texture(ic, c - ic.get_size() * 0.5)
			"current":
				draw_circle(c, r, RB.TOMATE)
				draw_arc(c, r, 0, TAU, 40, RB.INK, RB.px(2.5), true)
				_num(f, fs, c, RB.INK)
			_:
				var n := 14
				for i in n:
					var a0 := TAU * i / n
					draw_arc(c, r, a0, a0 + TAU / n * 0.55, 6, RB.LILAS, RB.px(2), true)
				_num(f, fs, c, RB.LILAS)

	func _num(f: Font, fs: int, c: Vector2, col: Color) -> void:
		var s := str(number)
		var sz := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(f, Vector2(c.x - sz.x * 0.5, c.y + f.get_ascent(fs) * 0.5 - RB.px(1.5)), s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## Thin horizontal bar with an optional second segment (storage, progress, emotion score).
class Bar extends Control:
	var value := 0.5
	var value2 := 0.0
	var color := RB.TOMATE
	var color2 := RB.GEMA
	var track := RB.BRANCO
	var outline := true
	var height_px := 14.0

	func _init() -> void:
		custom_minimum_size = Vector2(0, RB.px(height_px))
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(v: float) -> void:
		value = v
		queue_redraw()

	func _draw() -> void:
		var h := RB.px(height_px)
		var r := Rect2(0, (size.y - h) * 0.5, size.x, h)
		draw_style_box(RB.flat(track, 999), r)
		if value > 0.0:
			draw_style_box(RB.flat(color, 999), Rect2(r.position, Vector2(maxf(h, r.size.x * clampf(value, 0, 1)), h)))
		if value2 > 0.0:
			var x := r.size.x * value
			draw_style_box(RB.flat(color2, 0), Rect2(r.position + Vector2(x, 0), Vector2(r.size.x * value2, h)))
		if outline:
			var sb := RB.flat(Color.TRANSPARENT, 999)
			sb.draw_center = false
			sb.border_color = RB.INK
			sb.set_border_width_all(RB.pxi(2))
			draw_style_box(sb, r)


## Round progress ring with a big percentage in the middle (Exportando).
class Ring extends Control:
	var value := 0.0
	var caption := ""

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - RB.px(12)
		draw_arc(c, r, 0, TAU, 96, RB.AREIA, RB.px(18), true)
		if value > 0.0:
			draw_arc(c, r, -PI / 2, -PI / 2 + TAU * clampf(value, 0, 1), 96, RB.TOMATE, RB.px(18), true)
		var f := RB.display_font()
		var txt := "%d%%" % int(round(value * 100))
		var fs := RB.pxi(56)
		var sz := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		draw_string(f, Vector2(c.x - sz.x * 0.5, c.y + RB.px(10)), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RB.INK)
		if caption != "":
			var tf := RB.text_font(800)
			var ts := RB.pxi(14)
			var csz := tf.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, ts)
			draw_string(tf, Vector2(c.x - csz.x * 0.5, c.y + RB.px(40)), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, ts, RB.LILAS)


## Rounded box drawn with a dashed outline (arenas that don't fit, skeleton rows).
class DashedPanel extends PanelContainer:
	var fill := RB.BRANCO
	var dash_color := RB.LILAS
	var radius := 18.0

	func _init() -> void:
		add_theme_stylebox_override("panel", RB.with_margins(StyleBoxEmpty.new(), 12, 12))

	func _draw() -> void:
		draw_style_box(RB.flat(fill, radius), Rect2(Vector2.ZERO, size))
		var rr := RB.px(radius)
		var pts := PackedVector2Array()
		var steps := 10
		var corners := [Vector2(size.x - rr, rr), Vector2(size.x - rr, size.y - rr), Vector2(rr, size.y - rr), Vector2(rr, rr)]
		for ci in 4:
			for k in steps + 1:
				var a := -PI / 2 + PI / 2 * ci + PI / 2 * k / steps
				pts.append(corners[ci] + Vector2(cos(a), sin(a)) * rr)
		pts.append(pts[0])
		var dash := RB.px(7)
		var gap := RB.px(5)
		var w := RB.px(2.5)
		var carry := 0.0
		var drawing := true
		for i in pts.size() - 1:
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[i + 1]
			var seg := a.distance_to(b)
			var t := 0.0
			while t < seg:
				var left := (dash if drawing else gap) - carry
				var step := minf(left, seg - t)
				if drawing:
					draw_line(a.lerp(b, t / seg), a.lerp(b, (t + step) / seg), dash_color, w, true)
				t += step
				carry += step
				if carry >= (dash if drawing else gap) - 0.001:
					carry = 0.0
					drawing = not drawing


## The Rebuliço sticker logo: a tilted tomato plate with the name in Lilita One, plus two
## competitors peeking out.
class Logo extends Control:
	var scale_px := 1.0

	func _init() -> void:
		custom_minimum_size = Vector2(RB.px(300), RB.px(130))
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var k := minf(size.x / RB.px(300), size.y / RB.px(130))
		var c := size * 0.5
		var w := RB.px(270) * k
		var h := RB.px(88) * k
		draw_set_transform(c, deg_to_rad(-4), Vector2.ONE)
		var shadow := RB.flat(RB.INK, 26 * k)
		draw_style_box(shadow, Rect2(-w * 0.5 + RB.px(5) * k, -h * 0.5 + RB.px(8) * k, w, h))
		var plate := RB.flat(RB.TOMATE, 26 * k)
		plate.border_color = RB.INK
		plate.set_border_width_all(RB.pxi(5 * k))
		draw_style_box(plate, Rect2(-w * 0.5, -h * 0.5, w, h))
		var f := RB.display_font()
		var fs := RB.pxi(56 * k)
		var txt := "Rebuliço"
		var sz := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var p := Vector2(-sz.x * 0.5, f.get_ascent(fs) * 0.5 - RB.px(4) * k)
		draw_string_outline(f, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RB.pxi(9 * k), RB.INK)
		draw_string(f, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, RB.ALGODAO)
		draw_set_transform(Vector2.ZERO)
		var a := Avatar.texture_for("circulo", "#FFC531", "alegria", 52 * k)
		draw_texture(a, c + Vector2(w * 0.5 - RB.px(30) * k, -h * 0.5 - RB.px(34) * k))
		var b := Avatar.texture_for("triangulo", "#3FA9F5", "susto", 40 * k)
		draw_texture(b, c + Vector2(-w * 0.5 - RB.px(18) * k, h * 0.5 - RB.px(26) * k))


## Video scrubber: tomato progress, white knob, and dots on the track for eliminations (tomato)
## and podium finishes (yellow). Emits seek(seconds) while dragging or tapping.
class Scrub extends Control:
	signal seek(seconds: float)
	var total := 1.0
	var value := 0.0
	var markers: Array = []
	var _drag := false

	func _init() -> void:
		custom_minimum_size = Vector2(0, RB.px(36))
		focus_mode = Control.FOCUS_ALL
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		tooltip_text = "Linha do tempo: arraste para achar o lance"

	func set_value(v: float) -> void:
		if not _drag:
			value = v
			queue_redraw()

	func _x(t: float) -> float:
		var pad := RB.px(12)
		return pad + (size.x - pad * 2) * clampf(t / maxf(total, 0.01), 0, 1)

	func _draw() -> void:
		var y := size.y * 0.5
		var h := RB.px(12)
		var r := Rect2(0, y - h * 0.5, size.x, h)
		var track := RB.flat(RB.BRANCO, 999)
		track.border_color = RB.INK
		track.set_border_width_all(RB.pxi(2))
		draw_style_box(track, r)
		var fill := RB.flat(RB.TOMATE, 999)
		fill.border_color = RB.INK
		fill.set_border_width_all(RB.pxi(2))
		draw_style_box(fill, Rect2(r.position, Vector2(maxf(h, _x(value)), h)))
		for m in markers:
			var c := Vector2(_x(m["t"]), y)
			draw_circle(c, RB.px(6), RB.TOMATE if m["kind"] == "out" else RB.GEMA)
			draw_arc(c, RB.px(6), 0, TAU, 20, RB.INK, RB.px(2), true)
		var k := Vector2(_x(value), y)
		draw_circle(k, RB.px(12), RB.BRANCO)
		draw_arc(k, RB.px(12), 0, TAU, 32, RB.INK, RB.px(2.5), true)

	func _gui_input(event: InputEvent) -> void:
		var pos := Vector2.ZERO
		var act := false
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			_drag = event.pressed
			pos = event.position
			act = true
		elif event is InputEventMouseMotion and _drag:
			pos = event.position
			act = true
		elif event is InputEventScreenTouch:
			_drag = event.pressed
			pos = event.position
			act = true
		elif event is InputEventScreenDrag:
			pos = event.position
			act = true
		elif event.is_action_pressed("ui_left"):
			seek.emit(maxf(0, value - 5))
		elif event.is_action_pressed("ui_right"):
			seek.emit(minf(total, value + 5))
		if act:
			var pad := RB.px(12)
			value = clampf((pos.x - pad) / maxf(1, size.x - pad * 2), 0, 1) * total
			queue_redraw()
			if not _drag or event is InputEventMouseMotion or event is InputEventScreenDrag:
				seek.emit(value)
			accept_event()
