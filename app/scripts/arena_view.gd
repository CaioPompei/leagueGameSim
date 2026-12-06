class_name ArenaView
extends Node2D
## Draws one match from sim snapshots. Reads state only; never changes the simulation.

# Rebuliço palette (see ui/rb.gd)
const FLOOR := Color("#FFF7EE")
const FLOOR_DARK := Color("#F1E4D2")
const VOID := Color("#241133")
const INK := Color("#241133")
const EXPR_FACE := {"neutral": "neutro", "angry": "esforco", "scared": "susto", "happy": "alegria", "sad": "ko"}

var ppm := 80.0
var config: Dictionary = {}
var colors: Array[Color] = []
var prev := PackedFloat32Array()
var curr := PackedFloat32Array()
var obstacles := PackedFloat32Array()
var alpha := 1.0
var phase := 0
var platform_radius := 4.0
var leader := -1
var hit_until := {}       # competitor -> time (s) until "scared" face
var gone_at := {}         # competitor -> time it fell off (for the fall animation)
var finished_at := {}     # competitor -> {time, from} for the walk to the podium (race modes)
var texts: Array = []     # {text, pos (m), age, life, color, size}
var emotes := {}          # competitor -> {kind, age, life}: little signs over the head, no text
var time := 0.0
var manual_clock := false  # true while exporting: the exporter advances time one video frame at a time

var _font: Font
var _display: Font


func _ready() -> void:
	_font = RB.text_font(900)
	_display = RB.display_font()


func setup(cfg: Dictionary) -> void:
	config = cfg
	colors.clear()
	for c in cfg["competitors"]:
		colors.append(Color(c.get("color", "#888888")))


func push_text(text: String, pos_m: Vector2, color: Color, size := 46, life := 1.1) -> void:
	texts.append({"text": text, "pos": pos_m, "age": 0.0, "life": life, "color": color, "size": size})


## Shows a sign over a competitor's head: "anger", "heart", "sweat", "star", "tear", "shock".
## Reactions stay wordless (faces, signs, sound), as the design asks.
func emote(i: int, kind: String, life := 1.2) -> void:
	emotes[i] = {"kind": kind, "age": 0.0, "life": life}


func competitor_pos(i: int) -> Vector2:
	var raw := raw_pos(i)
	var k := i * SimC.STRIDE
	if curr.size() > k + SimC.F_PLACE and int(curr[k + SimC.F_STATUS]) == SimC.Status.FINISHED \
			and config.get("mode", {}).get("kind", "") != "last_standing":
		return _podium_pos(i, int(curr[k + SimC.F_PLACE]), raw)
	return raw


func raw_pos(i: int) -> Vector2:
	var k := i * SimC.STRIDE
	if curr.size() <= k + 1:
		return Vector2.ZERO
	var c := Vector2(curr[k], curr[k + 1])
	if prev.size() == curr.size():
		c = Vector2(prev[k], prev[k + 1]).lerp(c, alpha)
	return c


func _process(delta: float) -> void:
	if not manual_clock:
		advance(delta)


func advance(delta: float) -> void:
	time += delta
	for t in texts:
		t["age"] += delta
	texts = texts.filter(func(t): return t["age"] < t["life"])
	for k in emotes.keys():
		emotes[k]["age"] += delta
		if emotes[k]["age"] >= emotes[k]["life"]:
			emotes.erase(k)
	queue_redraw()


func _draw() -> void:
	if config.is_empty():
		return
	_draw_floor()
	_draw_obstacles()
	_draw_competitors()
	_draw_texts()


# ------------------------------------------------------------------ floor
func _draw_floor() -> void:
	var arena: Dictionary = config["arena"]
	var mode: Dictionary = config["mode"]
	var w: float = arena["width"] * ppm
	var h: float = arena["height"] * ppm
	var kind: String = mode["kind"]

	if kind == "last_standing":
		draw_rect(Rect2(0, 0, w, h), VOID)
		var c := Vector2(w, h) * 0.5
		var r0: float = mode.get("platform_radius", 4.0) * ppm
		draw_arc(c, r0, 0, TAU, 96, Color(1, 1, 1, 0.12), 4.0, true)
		var r := platform_radius * ppm
		draw_circle(c, r + 10, INK.lightened(0.15))
		draw_circle(c, r, Color("#FFC531"))
		draw_circle(c, r * 0.3, Color(1, 1, 1, 0.35))
		var segs := 36
		for k in segs:
			var a0 := TAU * k / segs
			draw_arc(c, r * 0.86, a0, a0 + TAU / segs * 0.5, 4, Color("#FF4B3E"), 8.0, true)
		draw_arc(c, r, 0, TAU, 128, INK, 8.0, true)
		return

	draw_rect(Rect2(0, 0, w, h), Color(config.get("floor", "#BDF2D5")))
	var track := StyleBoxFlat.new()
	track.bg_color = FLOOR
	track.border_color = INK
	track.set_border_width_all(8)
	track.set_corner_radius_all(int(0.5 * ppm))
	draw_style_box(track, Rect2(0.18 * ppm, 0.12 * ppm, w - 0.36 * ppm, h - 0.24 * ppm))
	for k in range(1, 8):
		draw_line(Vector2(0, h * k / 8.0), Vector2(w, h * k / 8.0), Color(0, 0, 0, 0.03), 2.0)

	var finish_y: float = mode.get("finish_y", 1.5) * ppm
	var start_y: float = mode.get("start_y", 14.5) * ppm
	var sq := 0.36 * ppm
	var x0 := 0.18 * ppm + 4.0
	var cols := int(floor((w - x0 * 2) / sq))
	sq = (w - x0 * 2) / cols
	for row in range(2):
		for col in range(cols):
			var dark := (row + col) % 2 == 0
			draw_rect(Rect2(x0 + col * sq, finish_y - sq + row * sq * 0.5 - sq * 0.25, sq, sq * 0.5), INK if dark else Color.WHITE)
	var dash := 0.4 * ppm
	var x := 0.0
	while x < w:
		draw_line(Vector2(x, start_y + 0.75 * ppm), Vector2(minf(x + dash * 0.6, w), start_y + 0.75 * ppm), Color(1, 1, 1, 0.8), 6.0)
		x += dash

	if kind == "red_light":
		_draw_judge(Vector2(w * 0.5, finish_y - 1.3 * ppm))


func _draw_judge(c: Vector2) -> void:
	var r := 0.6 * ppm
	draw_circle(c + Vector2(0, r * 0.5), r * 0.9, Color(0, 0, 0, 0.15))
	draw_circle(c, r, Color.WHITE)
	for k in range(-2, 3):
		var x := k * r * 0.38
		var half := sqrt(maxf(r * r - x * x, 0.0))
		draw_line(c + Vector2(x, -half), c + Vector2(x, half), INK, r * 0.16)
	draw_arc(c, r, 0, TAU, 48, INK, 4.0, true)
	if phase == SimC.Phase.RED:
		# turned around and watching
		for s in [-1, 1]:
			draw_circle(c + Vector2(s * r * 0.33, -r * 0.05), r * 0.24, Color.WHITE)
			draw_arc(c + Vector2(s * r * 0.33, -r * 0.05), r * 0.24, 0, TAU, 24, INK, 3.0, true)
			draw_circle(c + Vector2(s * r * 0.33, r * 0.03), r * 0.11, Color("#e5484d"))
	var light := Color("#30a46c") if phase != SimC.Phase.RED else Color("#e5484d")
	draw_circle(c + Vector2(r * 1.6, 0), r * 0.35, light)
	draw_arc(c + Vector2(r * 1.6, 0), r * 0.35, 0, TAU, 32, INK, 4.0, true)


# ------------------------------------------------------------------ obstacles
func _draw_obstacles() -> void:
	var defs: Array = config["arena"].get("obstacles", [])
	for j in range(defs.size()):
		var o: Dictionary = defs[j]
		var k := j * SimC.OBSTACLE_STRIDE
		var pos := Vector2(o.get("x", 0.0), o.get("y", 0.0))
		var ang: float = o.get("angle", 0.0)
		if obstacles.size() > k + 2:
			pos = Vector2(obstacles[k], obstacles[k + 1])
			ang = obstacles[k + 2]
		var p := pos * ppm
		match o.get("kind", "wall"):
			"bumper":
				var r: float = o.get("radius", 0.4) * ppm
				draw_circle(p + Vector2(0, r * 0.25), r, Color(0, 0, 0, 0.15))
				draw_circle(p, r, Color("#FF7AC6"))
				draw_circle(p, r * 0.5, Color.WHITE)
				draw_arc(p, r, 0, TAU, 40, INK, 4.0, true)
			"spinner":
				var hw: float = o.get("w", 2.0) * ppm * 0.5
				var hh: float = o.get("h", 0.25) * ppm * 0.5
				draw_set_transform(p, ang)
				draw_rect(Rect2(-hw, -hh, hw * 2, hh * 2), Color("#3FA9F5"))
				draw_rect(Rect2(-hw, -hh, hw * 2, hh * 2), INK, false, 4.0)
				draw_set_transform(Vector2.ZERO)
				draw_circle(p, hh * 1.6, Color("#FF4B3E"))
				draw_arc(p, hh * 1.6, 0, TAU, 24, INK, 4.0, true)
			_:
				var ww: float = o.get("w", 1.0) * ppm * 0.5
				var wh: float = o.get("h", 0.2) * ppm * 0.5
				draw_set_transform(p, ang)
				draw_rect(Rect2(-ww, -wh, ww * 2, wh * 2), INK)
				draw_set_transform(Vector2.ZERO)


# ------------------------------------------------------------------ competitors
func _draw_competitors() -> void:
	var comps: Array = config["competitors"]
	var n := mini(comps.size(), curr.size() / SimC.STRIDE)
	# draw eliminated first so active ones are on top
	var order := range(n)
	order.sort_custom(func(a, b): return _status(a) == SimC.Status.ELIMINATED and _status(b) != SimC.Status.ELIMINATED)
	for i in order:
		_draw_competitor(i, comps[i])
	for i in emotes.keys():
		if i < n and _status(i) == SimC.Status.ACTIVE:
			_draw_emote(i)


func _status(i: int) -> int:
	return int(curr[i * SimC.STRIDE + SimC.F_STATUS])


func _draw_competitor(i: int, def: Dictionary) -> void:
	var k := i * SimC.STRIDE
	var status := int(curr[k + SimC.F_STATUS])
	var frozen := curr[k + SimC.F_FROZEN] > 0.5
	var place := int(curr[k + SimC.F_PLACE])
	var pos_m := competitor_pos(i)
	var vel := Vector2(curr[k + SimC.F_VX], curr[k + SimC.F_VY])
	var ang := curr[k + SimC.F_ANGLE]
	var r: float = def.get("size", 0.45) * ppm
	var col: Color = colors[i]
	var p := pos_m * ppm
	var scale_k := 1.0
	var fade := 1.0

	if status == SimC.Status.ELIMINATED and not frozen:
		if not gone_at.has(i):
			gone_at[i] = time
		var t: float = (time - gone_at[i]) / 0.7
		if t >= 1.0:
			return
		scale_k = 1.0 - t * 0.8
		fade = 1.0 - t
		r *= scale_k

	# The face comes from the engine's social brain (what it wants, what just happened to it).
	var expr := "neutral"
	var face := int(curr[k + SimC.F_FACE]) if curr.size() > k + SimC.F_FACE else 0
	if status == SimC.Status.FINISHED or place == 1:
		expr = "happy"
	elif status == SimC.Status.ELIMINATED:
		expr = "sad"
	elif hit_until.get(i, 0.0) > time:
		expr = "scared"
	else:
		expr = ["neutral", "angry", "scared", "happy", "sad"][clampi(face, 0, 4)]
	# Showing off: a little bounce in place.
	if status == SimC.Status.ACTIVE and curr.size() > k + SimC.F_GOAL and int(curr[k + SimC.F_GOAL]) == SimC.Goal.POSE:
		r *= 1.0 + 0.1 * absf(sin(time * 11.0))
	# Rebuliço look: the same art as the app's avatars (shape, Berinjela outline, six faces),
	# kept upright so the face always reads.
	var look: String = def.get("look", {"box": "quadrado", "triangle": "triangulo"}.get(def.get("shape", "circle"), "circulo"))
	var hexc := "#" + col.to_html(false)
	if status == SimC.Status.ELIMINATED:
		hexc = "#" + col.lerp(Color("#9a98a8"), 0.45).to_html(false)
	var side := r / 0.34
	var tex := Avatar.texture_for(look, hexc, EXPR_FACE[expr], ceilf(side / RB.S / 4.0) * 4.0)
	draw_texture_rect(tex, Rect2(p - Vector2(side, side) * 0.5 + Vector2(0, side * 0.02), Vector2(side, side)), false, Color(1, 1, 1, fade))
	if frozen:
		var s := r * 1.3
		draw_rect(Rect2(p.x - s, p.y - s, s * 2, s * 2), Color(0.75, 0.92, 1.0, 0.55))
		draw_rect(Rect2(p.x - s, p.y - s, s * 2, s * 2), Color(1, 1, 1, 0.9), false, 4.0)
		draw_line(p + Vector2(-s * 0.7, -s * 0.5), p + Vector2(-s * 0.3, -s * 0.85), Color.WHITE, 4.0)
	if status == SimC.Status.ELIMINATED and fade > 0.9:
		_draw_cloud(p + Vector2(0, -r * 1.55), r)
	if i == leader and status == SimC.Status.ACTIVE:
		_draw_crown(p + Vector2(0, -r * 1.25), r)
	if place >= 1 and place <= 3 and status != SimC.Status.ELIMINATED:
		var medal: Color = [Color("#ffd23f"), Color("#d6d6e0"), Color("#d08b4f")][place - 1]
		draw_circle(p + Vector2(r * 0.85, -r * 0.85), r * 0.38, medal)
		draw_arc(p + Vector2(r * 0.85, -r * 0.85), r * 0.38, 0, TAU, 24, INK, 3.0, true)
		draw_string(_font, p + Vector2(r * 0.85 - 40, -r * 0.85 + 11), str(place), HORIZONTAL_ALIGNMENT_CENTER, 80, int(r * 0.55), INK)


func _podium_pos(i: int, place: int, crossed_at: Vector2) -> Vector2:
	# Finished racers line up above the finish line by place instead of piling up on it.
	if not finished_at.has(i):
		finished_at[i] = {"time": time, "from": crossed_at}
	var n: int = config["competitors"].size()
	var w: float = config["arena"]["width"]
	var finish_y: float = config["mode"].get("finish_y", 1.5)
	var target := Vector2(w * (float(place) - 0.5) / float(n), maxf(finish_y - 0.8, 0.5))
	var k := clampf((time - finished_at[i]["time"]) / 0.5, 0.0, 1.0)
	return (finished_at[i]["from"] as Vector2).lerp(target, k * k * (3.0 - 2.0 * k))


func _draw_face(c: Vector2, r: float, expr: String, vel: Vector2) -> void:
	var eye_dx := r * 0.33
	var eye_y := c.y - r * 0.18
	var eye_r := r * 0.22
	var look := vel.normalized() * r * 0.07 if vel.length() > 0.2 else Vector2.ZERO
	match expr:
		"happy":
			for s in [-1, 1]:
				draw_arc(Vector2(c.x + s * eye_dx, eye_y + eye_r * 0.4), eye_r * 0.8, PI, TAU, 16, INK, r * 0.1, true)
			draw_arc(Vector2(c.x, c.y + r * 0.12), r * 0.32, 0.15, PI - 0.15, 20, INK, r * 0.1, true)
			return
		"sad":
			for s in [-1, 1]:
				draw_circle(Vector2(c.x + s * eye_dx, eye_y), eye_r * 0.8, Color.WHITE)
				draw_circle(Vector2(c.x + s * eye_dx, eye_y + eye_r * 0.25), eye_r * 0.38, INK)
			draw_arc(Vector2(c.x, c.y + r * 0.48), r * 0.25, PI + 0.4, TAU - 0.4, 16, INK, r * 0.09, true)
			return
	var big := expr == "scared"
	for s in [-1, 1]:
		var e := Vector2(c.x + s * eye_dx, eye_y)
		draw_circle(e, eye_r * (1.25 if big else 1.0), Color.WHITE)
		draw_arc(e, eye_r * (1.25 if big else 1.0), 0, TAU, 20, INK, 2.0, true)
		draw_circle(e + look, eye_r * (0.38 if big else 0.5), INK)
	if expr == "angry":
		for s in [-1, 1]:
			var x0: float = c.x + s * eye_dx * 1.6
			var x1: float = c.x + s * eye_dx * 0.35
			draw_line(Vector2(x0, eye_y - eye_r * 1.4), Vector2(x1, eye_y - eye_r * 0.9), INK, r * 0.1)
		draw_line(Vector2(c.x - r * 0.18, c.y + r * 0.32), Vector2(c.x + r * 0.18, c.y + r * 0.32), INK, r * 0.09)
	elif big:
		draw_circle(Vector2(c.x, c.y + r * 0.32), r * 0.13, INK)
	else:
		draw_arc(Vector2(c.x, c.y + r * 0.1), r * 0.22, 0.4, PI - 0.4, 16, INK, r * 0.08, true)


func _draw_cloud(c: Vector2, r: float) -> void:
	var grey := Color("#8d8a9e")
	draw_circle(c + Vector2(-r * 0.3, 0), r * 0.28, grey)
	draw_circle(c + Vector2(r * 0.05, -r * 0.12), r * 0.34, grey)
	draw_circle(c + Vector2(r * 0.4, 0), r * 0.26, grey)
	for k in range(3):
		var x := c.x + (k - 1) * r * 0.3
		var off := fmod(time * 1.5 + k * 0.33, 1.0) * r * 0.3
		draw_line(Vector2(x, c.y + r * 0.3 + off), Vector2(x - r * 0.05, c.y + r * 0.42 + off), Color("#3e7bfa"), 3.0)


func _draw_crown(c: Vector2, r: float) -> void:
	var w := r * 0.75
	var h := r * 0.45
	var pts := PackedVector2Array([
		c + Vector2(-w * 0.5, h * 0.5), c + Vector2(-w * 0.5, -h * 0.3), c + Vector2(-w * 0.25, h * 0.05),
		c + Vector2(0, -h * 0.55), c + Vector2(w * 0.25, h * 0.05), c + Vector2(w * 0.5, -h * 0.3),
		c + Vector2(w * 0.5, h * 0.5)])
	draw_colored_polygon(pts, Color("#ffd23f"))
	pts.append(pts[0])
	draw_polyline(pts, INK, 3.0, true)


func _draw_emote(i: int) -> void:
	var e: Dictionary = emotes[i]
	var r: float = config["competitors"][i].get("size", 0.45) * ppm
	var age: float = e["age"]
	var pop := minf(age / 0.12, 1.0)
	var fade := clampf((e["life"] - age) / 0.25, 0.0, 1.0)
	var s := r * 0.55 * (0.6 + 0.4 * pop) * (1.0 + 0.06 * sin(age * 14.0))
	var c := competitor_pos(i) * ppm + Vector2(r * 0.8, -r * 1.25 - age * 6.0)
	var a := fade
	match str(e["kind"]):
		"anger":  # the cross-shaped vein
			var red := Color("#e5484d", a)
			for k in range(4):
				var ang := k * PI * 0.5 + PI * 0.25
				var d := Vector2.from_angle(ang)
				draw_arc(c + d * s * 0.62, s * 0.42, ang + PI * 0.62, ang + PI * 1.38, 10, red, maxf(3.0, s * 0.2), true)
		"heart":
			var pink := Color("#ff5fa2", a)
			draw_circle(c + Vector2(-s * 0.3, -s * 0.1), s * 0.36, pink)
			draw_circle(c + Vector2(s * 0.3, -s * 0.1), s * 0.36, pink)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.64, 0), c + Vector2(s * 0.64, 0), c + Vector2(0, s * 0.75)]), pink)
		"sweat", "tear":
			var blue := Color("#3e9bfa", a)
			var at := c if e["kind"] == "sweat" else competitor_pos(i) * ppm + Vector2(r * 0.35, -r * 0.05 + age * 18.0)
			var k2 := s * (1.0 if e["kind"] == "sweat" else 0.55)
			draw_circle(at + Vector2(0, k2 * 0.25), k2 * 0.38, blue)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-k2 * 0.36, k2 * 0.18), at + Vector2(k2 * 0.36, k2 * 0.18), at + Vector2(0, -k2 * 0.55)]), blue)
		"star":
			var pts := PackedVector2Array()
			for k in range(10):
				var ang := -PI * 0.5 + k * PI / 5.0 + age * 3.0
				pts.append(c + Vector2.from_angle(ang) * (s * 0.8 if k % 2 == 0 else s * 0.34))
			draw_colored_polygon(pts, Color("#FFC531", a))
			pts.append(pts[0])
			draw_polyline(pts, Color(INK, a), 2.5, true)
		"shock":
			var y := Color("#FFC531", a)
			for k in range(3):
				var ang := -PI * 0.5 + (k - 1) * 0.55
				var d := Vector2.from_angle(ang)
				draw_line(c + d * s * 0.2, c + d * s * 0.95, y, maxf(3.0, s * 0.18), true)


func _draw_texts() -> void:
	for t in texts:
		var k: float = t["age"] / t["life"]
		var p: Vector2 = t["pos"] * ppm + Vector2(0, -k * 60.0)
		var col: Color = t["color"]
		col.a = 1.0 - maxf(0.0, k - 0.6) / 0.4
		var size := int(t["size"] * (1.0 + 0.25 * (1.0 - minf(t["age"] / 0.15, 1.0))))
		var outline := Color(INK, col.a)
		draw_string_outline(_display, p - Vector2(300, 0), t["text"], HORIZONTAL_ALIGNMENT_CENTER, 600, size, 12, outline)
		draw_string(_display, p - Vector2(300, 0), t["text"], HORIZONTAL_ALIGNMENT_CENTER, 600, size, col)
