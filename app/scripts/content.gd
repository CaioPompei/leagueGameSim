class_name Content
extends RefCounted
## Built-in content. Everything here is plain data in the same shape the sim-core expects,
## so it can later move to JSON files / the cloud without code changes.

const ROSTER := [
	{"id": "red", "archetype": "bully", "name": "Red", "color": "#e5484d", "personality": {"aggression": 0.85, "caution": 0.25, "reaction": 0.35, "chaos": 0.45}},
	{"id": "blue", "archetype": "opportunist", "name": "Blue", "color": "#3e7bfa", "personality": {"aggression": 0.40, "caution": 0.70, "reaction": 0.30, "chaos": 0.20}},
	{"id": "green", "archetype": "loyal", "name": "Green", "color": "#30a46c", "personality": {"aggression": 0.30, "caution": 0.50, "reaction": 0.60, "chaos": 0.30}},
	{"id": "pink", "archetype": "proud", "name": "Pink", "color": "#f76ab4", "personality": {"aggression": 0.55, "caution": 0.40, "reaction": 0.45, "chaos": 0.65}},
	{"id": "purple", "archetype": "peacemaker", "name": "Purple", "color": "#8e4ec6", "personality": {"aggression": 0.65, "caution": 0.55, "reaction": 0.25, "chaos": 0.35}},
	{"id": "orange", "archetype": "vengeful", "name": "Orange", "color": "#f76b15", "personality": {"aggression": 0.75, "caution": 0.20, "reaction": 0.55, "chaos": 0.55}},
	{"id": "yellow", "archetype": "coward", "name": "Yellow", "color": "#f5b70a", "personality": {"aggression": 0.20, "caution": 0.80, "reaction": 0.50, "chaos": 0.15}},
	{"id": "cyan", "archetype": "chaotic", "name": "Cyan", "color": "#00a2c7", "personality": {"aggression": 0.50, "caution": 0.35, "reaction": 0.40, "chaos": 0.50}},
]

const SHAPES := ["circle", "box", "triangle"]

const MODES := {
	"race": {
		"title": "CRAZY RACE",
		"subtitle": "First across the line wins",
		"arena": {
			"width": 9.0, "height": 16.0, "view": "top", "walls": true,
			"obstacles": [
				{"kind": "bumper", "x": 2.2, "y": 11.0, "radius": 0.45},
				{"kind": "bumper", "x": 6.8, "y": 11.0, "radius": 0.45},
				{"kind": "bumper", "x": 4.5, "y": 8.6, "radius": 0.45},
				{"kind": "bumper", "x": 1.8, "y": 6.0, "radius": 0.45},
				{"kind": "bumper", "x": 7.2, "y": 6.0, "radius": 0.45},
				{"kind": "spinner", "x": 4.5, "y": 4.0, "w": 2.6, "h": 0.25, "spin": 2.2},
			],
		},
		"mode": {"kind": "race", "start_y": 14.5, "finish_y": 1.5, "max_seconds": 60.0},
	},
	"last_standing": {
		"title": "LAST ONE STANDING",
		"subtitle": "The arena shrinks. Fall off, you're out!",
		"bounce": 0.6,
		"arena": {
			"width": 9.0, "height": 16.0, "view": "top", "walls": false,
			"obstacles": [
				{"kind": "spinner", "x": 4.5, "y": 8.0, "w": 3.4, "h": 0.3, "spin": 1.6, "bounce": 0.6},
			],
		},
		"mode": {"kind": "last_standing", "platform_radius": 4.0, "min_platform_radius": 1.3, "shrink_start": 6.0, "max_seconds": 45.0},
	},
	"red_light": {
		"title": "RED LIGHT, GREEN LIGHT",
		"subtitle": "Move on red and you freeze!",
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": []},
		"mode": {"kind": "red_light", "start_y": 14.0, "finish_y": 3.0, "max_seconds": 90.0},
	},
}

const MODE_ORDER := ["race", "last_standing", "red_light"]


## 1 -> "1st", 2 -> "2nd", 11 -> "11th"
static func ordinal(n: int) -> String:
	var suffix := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1: suffix = "st"
			2: suffix = "nd"
			3: suffix = "rd"
	return "%d%s" % [n, suffix]


static func build_config(mode_id: String, count: int, match_seed: int, varied_shapes: bool) -> Dictionary:
	var preset: Dictionary = MODES[mode_id]
	var comps := []
	for i in range(clampi(count, 2, ROSTER.size())):
		var c: Dictionary = ROSTER[i].duplicate(true)
		c["shape"] = SHAPES[i % SHAPES.size()] if varied_shapes else "circle"
		c["size"] = 0.45
		c["speed"] = 3.0
		c["bounce"] = preset.get("bounce", 0.3)
		comps.append(c)
	return {
		"seed": match_seed,
		"title": preset["title"],
		"subtitle": preset["subtitle"],
		"mode_id": mode_id,
		"arena": preset["arena"].duplicate(true),
		"mode": preset["mode"].duplicate(true),
		"competitors": comps,
	}
