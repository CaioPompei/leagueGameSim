class_name Avatar
extends Control
## A competitor drawn the Rebuliço way: flat shape, Berinjela outline, shine, ground shadow and one
## of six faces. The art is generated as SVG (ported from the caderno's generator) and rasterised
## once per look, so the screens show exactly what the caderno shows.

const SHAPES := ["circulo", "quadrado", "triangulo", "hexagono", "capsula"]
const SHAPE_LABEL := {"circulo": "Círculo", "quadrado": "Quadrado", "triangulo": "Triângulo", "hexagono": "Hexágono", "capsula": "Cápsula"}
const EXPRS := ["neutro", "esforco", "susto", "dor", "alegria", "ko"]
const EXPR_LABEL := {"neutro": "Neutro", "esforco": "Esforço", "susto": "Susto", "dor": "Dor", "alegria": "Alegria", "ko": "KO"}
const INK := "#241133"

@export var shape := "circulo":
	set(v):
		shape = v
		_dirty()
@export var color := "#FFC531":
	set(v):
		color = v
		_dirty()
@export var expr := "neutro":
	set(v):
		expr = v
		_dirty()
## Size of the square the avatar fits in, in mockup px.
@export var size_px := 56.0:
	set(v):
		size_px = v
		custom_minimum_size = Vector2(RB.px(v), RB.px(v))
		_dirty()
## Draws a red cross over the face (eliminated, on the bench).
var crossed := false:
	set(v):
		crossed = v
		queue_redraw()

static var _cache: Dictionary = {}
var _tex: Texture2D


static func make(c: Dictionary, size_mock := 56.0, face := "neutro") -> Avatar:
	var a := Avatar.new()
	a.shape = c.get("shape", "circulo")
	a.color = c.get("color", "#FFC531")
	a.expr = face
	a.size_px = size_mock
	a.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return a


func _dirty() -> void:
	_tex = null
	queue_redraw()


func _draw() -> void:
	if _tex == null:
		_tex = texture_for(shape, color, expr, size_px)
	var side := minf(size.x, size.y)
	var r := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
	draw_texture_rect(_tex, r, false)
	if crossed:
		var c := r.get_center()
		var d := side * 0.32
		var w := maxf(2.0, side * 0.07)
		draw_line(c + Vector2(-d, -d), c + Vector2(d, d), RB.ERRO, w, true)
		draw_line(c + Vector2(d, -d), c + Vector2(-d, d), RB.ERRO, w, true)


static func texture_for(kind: String, col: String, face: String, size_mock: float) -> Texture2D:
	var key := "%s|%s|%s|%d" % [kind, col, face, int(size_mock)]
	if _cache.has(key):
		return _cache[key]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="-50 -48 100 100">%s</svg>' % body_svg(kind, col, 34.0, face)
	var img := Image.new()
	img.load_svg_from_string(svg, size_mock / 100.0 * RB.S)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


static func f(x: float) -> String:
	return String.num(x, 1)


static func _poly(n: int, r: float, rot := -90.0, dy := 0.0) -> String:
	var parts := PackedStringArray()
	for i in n:
		var a := deg_to_rad(rot + 360.0 * i / n)
		parts.append("%s,%s" % [f(r * cos(a)), f(r * sin(a) + dy)])
	return " ".join(parts)


## Returns [svg element without its closing fill attributes, face y offset].
static func shape_tag(kind: String, r: float) -> Array:
	match kind:
		"quadrado":
			return ['<rect x="%s" y="%s" width="%s" height="%s" rx="%s"' % [f(-r * .9), f(-r * .9), f(r * 1.8), f(r * 1.8), f(r * .3)], 0.0]
		"triangulo":
			return ['<polygon points="%s"' % _poly(3, r * 1.25, -90.0, r * .18), r * .3]
		"hexagono":
			return ['<polygon points="%s"' % _poly(6, r * 1.04, 0.0), 0.0]
		"capsula":
			return ['<rect x="%s" y="%s" width="%s" height="%s" rx="%s"' % [f(-r * 1.15), f(-r * .82), f(r * 2.3), f(r * 1.64), f(r * .82)], 0.0]
	return ['<circle r="%s"' % f(r), 0.0]


static func body_svg(kind: String, col: String, r: float, face: String) -> String:
	var st: Array = shape_tag(kind, r)
	var dy: float = st[1]
	var o := PackedStringArray()
	o.append('<ellipse cx="0" cy="%s" rx="%s" ry="%s" fill="%s" opacity=".18"/>' % [f(r * 1.02), f(r * .95), f(r * .26), INK])
	o.append('%s fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round"/>' % [st[0], col, INK, f(r * .12)])
	var hx := -r * .42
	var hy := -r * .48 + dy * .3
	o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" transform="rotate(-35 %s %s)" fill="#fff" opacity=".55"/>' % [f(hx), f(hy), f(r * .2), f(r * .11), f(hx), f(hy)])
	o.append('<g transform="translate(0,%s)">%s</g>' % [f(dy), face_svg(face, r)])
	return "".join(o)


static func face_svg(face: String, r: float) -> String:
	var ink := INK
	var sclera := "#fff"
	var tongue := "#ff6f86"
	var blush := "#FF7AC6"
	var drop := "#5bc0ff"
	var lw := r * .09
	var ex := r * .34
	var ey := -r * .1
	var er := r * .2
	var S := 'stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round" fill="none"' % [ink, f(lw)]
	var o: Array = []
	var eye := func(x: float, big := 1.0, pup := .5, look := Vector2(r * .03, r * .03)) -> void:
		o.append('<circle cx="%s" cy="%s" r="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [f(x), f(ey), f(er * big), sclera, ink, f(lw * .7)])
		o.append('<circle cx="%s" cy="%s" r="%s" fill="%s"/>' % [f(x + look.x), f(ey + look.y), f(er * pup * big), ink])
	match face:
		"esforco":
			for s in [-1.0, 1.0]:
				o.append('<path d="M%s,%s L%s,%s L%s,%s" %s/>' % [f(s * (ex + er)), f(ey - er * .9), f(s * (ex - er * .7)), f(ey), f(s * (ex + er)), f(ey + er * .9), S])
			o.append('<rect x="%s" y="%s" width="%s" height="%s" rx="%s" fill="%s" stroke="%s" stroke-width="%s"/>' % [f(-r * .26), f(r * .23), f(r * .52), f(r * .18), f(r * .05), sclera, ink, f(lw * .8)])
			o.append('<path d="M%s,%s H%s M0,%s V%s" stroke="%s" stroke-width="%s"/>' % [f(-r * .26), f(r * .32), f(r * .26), f(r * .23), f(r * .41), ink, f(lw * .5)])
			o.append('<path d="M%s,%s q%s,%s 0,%s q%s,%s 0,%sz" fill="%s"/>' % [f(r * .78), f(-r * .62), f(r * .1), f(r * .16), f(r * .24), f(-r * .1), f(-r * .08), f(-r * .24), drop])
		"susto":
			eye.call(-ex, 1.3, .28, Vector2.ZERO)
			eye.call(ex, 1.3, .28, Vector2.ZERO)
			for s in [-1.0, 1.0]:
				o.append('<path d="M%s,%s Q%s,%s %s,%s" %s/>' % [f(s * (ex - er)), f(ey - er * 1.9), f(s * ex), f(ey - er * 2.5), f(s * (ex + er)), f(ey - er * 2), S])
			o.append('<ellipse cx="0" cy="%s" rx="%s" ry="%s" fill="%s"/>' % [f(r * .4), f(r * .12), f(r * .16), ink])
		"dor":
			o.append('<path d="M%s,%s Q%s,%s %s,%s" %s/>' % [f(-ex - er), f(ey), f(-ex), f(ey + er * .5), f(-ex + er), f(ey), S])
			eye.call(ex, .9, .45, Vector2(0, r * .02))
			for s in [-1.0, 1.0]:
				o.append('<path d="M%s,%s L%s,%s" %s/>' % [f(s * (ex + er)), f(ey - er * 1.3), f(s * (ex - er * .8)), f(ey - er * 1.9), S])
			o.append('<path d="M%s,%s q%s,%s %s,0 t%s,0 t%s,0 t%s,0" %s/>' % [f(-r * .24), f(r * .38), f(r * .06), f(-r * .09), f(r * .12), f(r * .12), f(r * .12), f(r * .12), S])
			o.append('<path d="M%s,%s q%s,%s 0,%s q%s,%s 0,%sz" fill="%s"/>' % [f(-ex + er * .3), f(ey + er * .9), f(r * .07), f(r * .12), f(r * .18), f(-r * .07), f(-r * .06), f(-r * .18), drop])
		"alegria":
			for s in [-1.0, 1.0]:
				o.append('<path d="M%s,%s Q%s,%s %s,%s" %s/>' % [f(s * ex - er), f(ey + er * .35), f(s * ex), f(ey - er * 1.1), f(s * ex + er), f(ey + er * .35), S])
			o.append('<path d="M%s,%s Q0,%s %s,%sZ" fill="%s" stroke="%s" stroke-width="%s" stroke-linejoin="round"/>' % [f(-r * .27), f(r * .2), f(r * .72), f(r * .27), f(r * .2), ink, ink, f(lw * .6)])
			o.append('<ellipse cx="0" cy="%s" rx="%s" ry="%s" fill="%s"/>' % [f(r * .4), f(r * .1), f(r * .055), tongue])
			for s in [-1.0, 1.0]:
				o.append('<ellipse cx="%s" cy="%s" rx="%s" ry="%s" fill="%s" opacity=".7"/>' % [f(s * r * .58), f(r * .14), f(r * .12), f(r * .07), blush])
		"ko":
			for s in [-1.0, 1.0]:
				var x: float = s * ex
				var d := er * .75
				o.append('<path d="M%s,%s L%s,%s M%s,%s L%s,%s" %s/>' % [f(x - d), f(ey - d), f(x + d), f(ey + d), f(x + d), f(ey - d), f(x - d), f(ey + d), S])
			o.append('<path d="M%s,%s Q%s,%s 0,%s T%s,%s" %s/>' % [f(-r * .2), f(r * .34), f(-r * .07), f(r * .28), f(r * .34), f(r * .2), f(r * .34), S])
			o.append('<path d="M%s,%s q%s,%s %s,%s l%s,%sz" fill="%s"/>' % [f(r * .02), f(r * .35), f(r * .04), f(r * .2), f(r * .13), f(r * .08), f(-r * .02), f(-r * .1), tongue])
		_:
			eye.call(-ex)
			eye.call(ex)
			o.append('<path d="M%s,%s Q0,%s %s,%s" %s/>' % [f(-r * .17), f(r * .33), f(r * .4), f(r * .17), f(r * .33), S])
	return "".join(PackedStringArray(o))
