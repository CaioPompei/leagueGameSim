class_name FxLayer
extends Node2D
## Visual effects locked to the simulation clock: POOF, impact, elimination, freeze, GO and victory
## confetti, plus the screen shake.
##
## Every effect is a pure function of (clock - spawn tick): its particles are drawn from a seeded
## random generator when it spawns and their positions are computed in closed form at draw time
## (drag and gravity integrated analytically). Nothing advances by the frame's delta, so the
## preview (any speed, paused, interpolated between ticks) and the exported video (one frame per
## tick) show exactly the same thing at the same tick. Godot's GPUParticles2D/CPUParticles2D
## advance with the process delta instead, which the exporter does not drive, so they drift in
## the video: put new effects here rather than in particle nodes.
##
## Usage: add as a child of ArenaView (it draws on top, in the view's pixel space), call spawn_*()
## from the sim events and set_clock() every frame with the displayed time in ticks.

enum Kind { POOF, IMPACT, SPARKS, RING, FREEZE, CONFETTI, DASH }

const TPS := 60.0
const INK := Color("#241133")
const STAR := Color("#FFC531")
const ERROR := Color("#E5243B")
const CONFETTI_COLORS := [Color("#FF4B3E"), Color("#FFC531"), Color("#3FA9F5"), Color("#2EC27E"), Color("#FF7AC6"), Color("#FFF7EE")]

const SHAKE_PX := 14.0
const SHAKE_SECONDS := 0.18
const SHAKE_HZ := 30.0
const SHAKE_MIN_GAP := 15  # ticks (250 ms)

var ppm := 80.0
var clock := 0.0           # displayed time, in ticks (fractional between ticks in the preview)
var effects: Array = []    # {kind, tick, life (s), pos (px), color, scale, parts}
var shakes: Array = []     # {tick, amp}
var _last_shake_tick := -1000


## Displayed time in ticks. Effects whose spawn tick is still ahead stay hidden until then.
func set_clock(ticks: float) -> void:
	clock = ticks
	var keep: Array = []
	for e in effects:
		if (clock - e["tick"]) / TPS < e["life"]:
			keep.append(e)
	effects = keep
	queue_redraw()


func clear() -> void:
	effects.clear()
	shakes.clear()
	_last_shake_tick = -1000
	clock = 0.0
	queue_redraw()


## Offset for the arena (14 px at 30 Hz, exponential decay over 180 ms).
func shake_offset() -> Vector2:
	var off := Vector2.ZERO
	for s in shakes:
		var age: float = (clock - s["tick"]) / TPS
		if age < 0.0 or age > SHAKE_SECONDS:
			continue
		var k: float = s["amp"] * exp(-age / (SHAKE_SECONDS * 0.35))
		var w := TAU * SHAKE_HZ * age
		off += Vector2(sin(w), cos(w * 1.3 + 1.1)) * k
	return off


# ------------------------------------------------------------------ spawning
## Cloud puff + little stars where a competitor vanishes (380 ms).
func spawn_poof(tick: int, pos_m: Vector2, color: Color, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.POOF, seed_salt)
	var parts: Array = []
	for i in range(8):
		var a := TAU * i / 8.0 + rng.randf_range(-0.3, 0.3)
		parts.append({"dir": Vector2.from_angle(a), "dist": rng.randf_range(0.45, 0.8), "r": rng.randf_range(0.28, 0.42)})
	for i in range(10):
		var a := rng.randf_range(0.0, TAU)
		parts.append({"star": true, "dir": Vector2.from_angle(a), "speed": rng.randf_range(260.0, 520.0), "spin": rng.randf_range(-8.0, 8.0)})
	_add(Kind.POOF, tick, 0.38, pos_m, color, 1.0, parts)


## Star burst + shake on a strong hit (strength 0..1 scales it; up to 1.5 for a landed dash).
func spawn_impact(tick: int, pos_m: Vector2, strength: float, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.IMPACT, seed_salt)
	var parts: Array = []
	for i in range(6):
		parts.append({"dir": Vector2.from_angle(rng.randf_range(0.0, TAU)), "speed": rng.randf_range(300.0, 600.0)})
	_add(Kind.IMPACT, tick, 0.3, pos_m, STAR, lerpf(0.8, 1.25, clampf(strength, 0.0, 1.5)), parts)
	if tick - _last_shake_tick >= SHAKE_MIN_GAP:
		_last_shake_tick = tick
		shakes.append({"tick": tick, "amp": SHAKE_PX * lerpf(0.6, 1.0, clampf(strength, 0.0, 1.0))})
		if shakes.size() > 8:
			shakes.pop_front()


## Speed lines trailing a competitor that launches a dash (260 ms). `dir` is the dash direction.
func spawn_dash(tick: int, pos_m: Vector2, dir: Vector2, color: Color, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.DASH, seed_salt)
	var parts: Array = []
	for i in range(5):
		parts.append({"off": rng.randf_range(-0.6, 0.6), "len": rng.randf_range(0.7, 1.2), "lag": rng.randf_range(0.0, 0.25)})
	_add(Kind.DASH, tick, 0.26, pos_m, color, 1.0, parts)
	effects[-1]["dir"] = dir.normalized() if dir.length() > 0.001 else Vector2.UP


## Three sparks on a light hit (200 ms).
func spawn_sparks(tick: int, pos_m: Vector2, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.SPARKS, seed_salt)
	var parts: Array = []
	for i in range(3):
		parts.append({"dir": Vector2.from_angle(rng.randf_range(0.0, TAU)), "speed": rng.randf_range(250.0, 420.0)})
	_add(Kind.SPARKS, tick, 0.2, pos_m, Color.WHITE, 1.0, parts)


## Expanding ring: bumper hits (pink, 200 ms) and eliminations (red, 300 ms).
func spawn_ring(tick: int, pos_m: Vector2, color: Color, size := 1.0, life := 0.2) -> void:
	_add(Kind.RING, tick, life, pos_m, color, size, [])


## Ice flash: a white ring and glints that shine once (600 ms).
func spawn_freeze(tick: int, pos_m: Vector2, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.FREEZE, seed_salt)
	var parts: Array = []
	for i in range(6):
		parts.append({"dir": Vector2.from_angle(TAU * i / 6.0 + rng.randf_range(-0.2, 0.2)), "dist": rng.randf_range(0.9, 1.4)})
	_add(Kind.FREEZE, tick, 0.6, pos_m, Color("#BFEFFF"), 1.0, parts)


## Confetti burst (gravity 900 px/s²): 40 pieces on GO, 120 in the winner's colours on victory.
func spawn_confetti(tick: int, pos_m: Vector2, count: int, colors: Array, life := 2.4, up := 1.0, seed_salt := 0) -> void:
	var rng := _rng(tick, Kind.CONFETTI, seed_salt)
	var parts: Array = []
	for i in range(count):
		var a := -PI / 2.0 + rng.randf_range(-1.1, 1.1)
		parts.append({
			"v": Vector2.from_angle(a) * rng.randf_range(500.0, 1250.0) * up,
			"color": colors[rng.randi() % colors.size()],
			"w": rng.randf_range(10.0, 18.0), "h": rng.randf_range(6.0, 10.0),
			"rot": rng.randf_range(0.0, TAU), "spin": rng.randf_range(-9.0, 9.0),
			"flip": rng.randf_range(5.0, 12.0), "drag": rng.randf_range(1.2, 2.2),
		})
	_add(Kind.CONFETTI, tick, life, pos_m, Color.WHITE, 1.0, parts)


func _add(kind: int, tick: int, life: float, pos_m: Vector2, color: Color, scale_k: float, parts: Array) -> void:
	effects.append({"kind": kind, "tick": tick, "life": life, "pos_m": pos_m, "color": color, "scale": scale_k, "parts": parts})


## Same seed for the same effect on the same tick, in the preview and in the video.
func _rng(tick: int, kind: int, salt: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = hash([tick, kind, salt])
	return r


# ------------------------------------------------------------------ drawing
func _draw() -> void:
	var px := ppm / 100.0  # effect sizes are tuned for 100 px per metre (a 9 m arena ≈ 900 px)
	for e in effects:
		var age: float = (clock - e["tick"]) / TPS
		if age < 0.0 or age >= e["life"]:
			continue
		var p: Vector2 = e["pos_m"] * ppm
		var k: float = age / e["life"]
		match int(e["kind"]):
			Kind.POOF: _draw_poof(e, p, age, k, px)
			Kind.IMPACT: _draw_impact(e, p, age, k, px)
			Kind.SPARKS: _draw_sparks(e, p, age, k, px)
			Kind.RING: _draw_ring(e, p, k, px)
			Kind.FREEZE: _draw_freeze(e, p, age, k, px)
			Kind.CONFETTI: _draw_confetti(e, p, age, k, px)
			Kind.DASH: _draw_dash(e, p, k, px)


static func _out_cubic(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _drift(v: float, drag: float, t: float) -> float:
	return v * (1.0 - exp(-drag * t)) / drag


func _draw_poof(e: Dictionary, p: Vector2, age: float, k: float, px: float) -> void:
	var grow := _out_cubic(k)
	var fade := clampf((e["life"] - age) / 0.16, 0.0, 1.0)  # alpha goes in the last 160 ms
	var cloud := Color("#FFF7EE")
	var tint: Color = (e["color"] as Color).lerp(cloud, 0.65)
	for part in e["parts"]:
		if part.has("star"):
			var d: float = _drift(part["speed"], 5.0, age) * px
			var c: Vector2 = p + part["dir"] * d
			_star(c, 9.0 * px * (1.0 - k * 0.5), 5, part["spin"] * age, Color(STAR, fade))
			continue
		var c: Vector2 = p + part["dir"] * (part["dist"] * 55.0 * px * grow)
		var r: float = part["r"] * 60.0 * px * (0.4 + 0.6 * grow)
		draw_circle(c, r + 3.0 * px, Color(INK, 0.9 * fade))
		draw_circle(c, r, Color(tint, fade))


func _draw_impact(e: Dictionary, p: Vector2, age: float, k: float, px: float) -> void:
	var s: float = e["scale"]
	var pop := minf(age / 0.08, 1.0)
	var size := 62.0 * px * s * (pop * 1.1 if age < 0.08 else 1.1 - 0.1 * (age - 0.08) / 0.22)
	var a := 1.0 - maxf(0.0, (age - 0.14) / 0.16)
	_star(p, size + 5.0 * px, 8, 0.2, Color(INK, a), 0.45)
	_star(p, size, 8, 0.2, Color(STAR, a), 0.45)
	_star(p, size * 0.45, 8, 0.2, Color(1, 1, 1, a), 0.45)
	for part in e["parts"]:
		var d: float = _drift(part["speed"], 6.0, age) * px
		var c: Vector2 = p + part["dir"] * (size * 0.6 + d)
		draw_line(c, c + part["dir"] * 14.0 * px * (1.0 - k), Color(INK, a), 4.0 * px)


func _draw_dash(e: Dictionary, p: Vector2, k: float, px: float) -> void:
	var d: Vector2 = e["dir"]
	var side := Vector2(-d.y, d.x)
	var col: Color = (e["color"] as Color).lerp(Color.WHITE, 0.4)
	for part in e["parts"]:
		var a := clampf(1.0 - k - part["lag"], 0.0, 1.0)
		if a <= 0.0:
			continue
		var start: Vector2 = p - d * 50.0 * px + side * part["off"] * 40.0 * px
		var end: Vector2 = start - d * 140.0 * px * part["len"] * (0.4 + 0.6 * a)
		draw_line(start, end, Color(INK, a * 0.8), 13.0 * px)
		draw_line(start, end, Color(col, a), 8.0 * px)


func _draw_sparks(e: Dictionary, p: Vector2, age: float, k: float, px: float) -> void:
	for part in e["parts"]:
		var d: float = _drift(part["speed"], 7.0, age) * px
		var c: Vector2 = p + part["dir"] * (14.0 * px + d)
		draw_line(c, c + part["dir"] * 12.0 * px * (1.0 - k), Color(1, 1, 1, 1.0 - k), 4.0 * px)


func _draw_ring(e: Dictionary, p: Vector2, k: float, px: float) -> void:
	var r: float = 30.0 * px * e["scale"] * (0.6 + 1.2 * _out_cubic(k))
	draw_arc(p, r, 0.0, TAU, 40, Color(e["color"], 1.0 - k), 6.0 * px * (1.0 - k * 0.6), true)


func _draw_freeze(e: Dictionary, p: Vector2, age: float, k: float, px: float) -> void:
	var col: Color = e["color"]
	var grow := _out_cubic(minf(age / 0.22, 1.0))
	draw_arc(p, 60.0 * px * grow, 0.0, TAU, 40, Color(col, 1.0 - k), 5.0 * px, true)
	var shine := sin(PI * clampf((age - 0.1) / 0.5, 0.0, 1.0))
	for part in e["parts"]:
		var c: Vector2 = p + part["dir"] * part["dist"] * 45.0 * px * grow
		_star(c, 12.0 * px * shine, 4, 0.0, Color(1, 1, 1, shine), 0.3)


func _draw_confetti(e: Dictionary, p: Vector2, age: float, k: float, px: float) -> void:
	const G := 900.0
	var fade := clampf((e["life"] - age) / 0.4, 0.0, 1.0)
	for part in e["parts"]:
		var drag: float = part["drag"]
		var v: Vector2 = part["v"]
		# Closed form of v' = g - drag * v: position after `age` seconds, no frame stepping.
		var x := _drift(v.x, drag, age)
		var y := (v.y + G / drag) * (1.0 - exp(-drag * age)) / drag - G * age / drag
		var c := p + Vector2(x, y) * px
		var rot: float = part["rot"] + part["spin"] * age
		var w: float = part["w"] * px * absf(cos(part["flip"] * age))
		var h: float = part["h"] * px
		var ax := Vector2.from_angle(rot)
		var ay := Vector2(-ax.y, ax.x)
		var pts := PackedVector2Array([c - ax * w - ay * h, c + ax * w - ay * h, c + ax * w + ay * h, c - ax * w + ay * h])
		draw_colored_polygon(pts, Color(part["color"], fade))


func _star(c: Vector2, r: float, points: int, rot: float, color: Color, inner := 0.5) -> void:
	if r <= 0.5:
		return
	var pts := PackedVector2Array()
	for i in range(points * 2):
		var a := rot + PI * i / points - PI / 2.0
		pts.append(c + Vector2.from_angle(a) * (r if i % 2 == 0 else r * inner))
	draw_colored_polygon(pts, color)
