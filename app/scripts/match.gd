extends Control
## One match: runs the ArenaSim at a fixed 60 Hz, interpolates for the screen, turns sim events
## into on-screen reactions and lays out the 9:16 video overlay (title, roster, phase, footer).
##
## In export mode (set by the video exporter before the node enters the tree) nothing runs on its
## own: the exporter calls advance_frame() once per video frame, which steps exactly one sim tick,
## and the buttons are left out of the picture.

const HEADER_H := 520.0
const FOOTER_H := 150.0
const SIDE_MARGIN := 60.0

## Emitted instead of showing the results card when the match is embedded in an app screen.
signal finished(ranking: PackedInt32Array)

const HIT_WORDS := ["POW!", "BAM!", "TUM!", "PLOFT!"]

## Opening hook (see _hook_question): one open question in the phase sticker during the countdown,
## answered only by the winner, so whoever scrolls past knows at once what to watch for. "JÁ!" is
## small, short and sits above the arena's middle, so the first moves and hits are not covered.
const HOOK_QUESTIONS := {
	"race": "Quem chega primeiro?",
	"last_standing": "Quem fica de pé?",
	"red_light": "Quem chega sem congelar?",
}
const GO_FLASH_SECONDS := 0.4
const COUNT_FONT := 240
const GO_FONT := 130

var sim: RefCounted
var cfg: Dictionary
var view: ArenaView
var arena_holder: Control
var title_label: Label
var subtitle_label: Label
var phase_panel: PanelContainer
var phase_label: Label
var roster_row: HBoxContainer
var roster_cards: Array = []
var footer_label: Label
var bench_panel: PanelContainer
var bench_row: HBoxContainer
var bench_avatars := {}
var big_label: Label
var controls: HBoxContainer
var speed_button: Button
var pause_button: Button
var results: PanelContainer
var fx: FxLayer              # effects locked to the sim clock (same in the preview and the video)
var sound: MatchSound        # live sound in the preview; the export mixes its own track offline
var fx_clock := 0.0          # displayed time in ticks: tick - 1 + interpolation alpha

var event_cursor := 0
var acc := 0.0
var speed := 1.0
var paused := false:
	set(v):
		paused = v
		if sound:
			sound.set_paused(v)  # app screens toggle `paused` directly
var clean_mode := false
var go_flash := 0.0
var results_shown := false
var export_mode := false
var embedded := false   # hosted by an app screen: no buttons, no results card, emits finished
var lead_changes := 0
var top_inset := 0.0    # extra room at the top for an app screen's own buttons (watch screen)
var go_done := false


func _ready() -> void:
	theme = Game.make_theme()
	if cfg.is_empty():
		cfg = Game.config if not Game.config.is_empty() else Game.make_config()
	_build_ui()
	# The view's animations follow the sim clock, not the wall clock (see _sync_clock).
	view.manual_clock = true
	controls.visible = not export_mode and not embedded
	if not export_mode:
		sound = MatchSound.new()
		add_child(sound)
	sim = Game.new_sim()
	if sim == null:
		big_label.text = tr("ArenaSim extension missing")
		return
	_start()
	resized.connect(_layout)
	_layout()


func _start() -> void:
	sim.setup(cfg)
	event_cursor = 0
	acc = 0.0
	go_flash = 0.0
	results_shown = false
	lead_changes = 0
	if bench_row:
		for a in bench_avatars.values():
			a.queue_free()
		bench_avatars.clear()
	if results:
		results.queue_free()
		results = null
	view.setup(cfg)
	view.prev = PackedFloat32Array()
	view.curr = sim.get_competitor_states()
	view.obstacles = sim.get_obstacle_states()
	view.hit_until.clear()
	view.gone_at.clear()
	view.finished_at.clear()
	view.texts.clear()
	view.emotes.clear()
	fx.clear()
	fx_clock = 0.0
	go_done = false
	if sound:
		sound.setup(cfg)
		sound.set_paused(paused)
	footer_label.text = _footer_text()
	_process_events()
	_refresh_overlay()


# ------------------------------------------------------------------ loop
func _process(delta: float) -> void:
	if not export_mode:
		_advance(delta)
		_sync_clock(delta)


## Export mode: one video frame = one sim tick, whatever the real frame time is.
func advance_frame(dt: float = SimC.DT) -> void:
	acc = 0.0
	_advance(dt)
	view.alpha = 1.0  # draw the tick just simulated, no interpolation between video frames
	_sync_clock(dt)


## Moves the effects and the view's animations to the displayed time: tick - 1 + alpha while the
## match runs (the view interpolates from the previous tick to the current one), then on by the
## frame time (scaled by the speed, frozen while paused) once it is over. In export mode alpha is 1
## and each frame is one tick, so the video shows the effects exactly as the preview does.
func _sync_clock(delta: float) -> void:
	if sim == null or not sim.is_ready():
		return
	var c: float
	if sim.is_done():
		c = fx_clock + (0.0 if paused else delta * speed * SimC.TICKS_PER_SECOND)
	else:
		c = float(sim.get_tick()) - 1.0 + view.alpha
	c = maxf(c, fx_clock)
	view.advance((c - fx_clock) / SimC.TICKS_PER_SECOND)
	fx_clock = c
	fx.ppm = view.ppm
	fx.set_clock(fx_clock)
	view.position = fx.shake_offset()


func _advance(delta: float) -> void:
	if sim == null or not sim.is_ready():
		return
	go_flash = maxf(0.0, go_flash - delta)
	if not paused:
		acc += delta * speed
		if export_mode:
			acc = SimC.DT
		var steps := 0
		while acc >= SimC.DT and steps < 12 and not sim.is_done():
			view.prev = view.curr
			sim.step(1)
			view.curr = sim.get_competitor_states()
			_process_events()
			acc -= SimC.DT
			steps += 1
		if sim.is_done():
			acc = 0.0
		if sound:
			sound.update(sim)
	view.alpha = clampf(acc / SimC.DT, 0.0, 1.0)
	view.obstacles = sim.get_obstacle_states()
	view.phase = sim.get_phase()
	view.platform_radius = sim.get_platform_radius()
	view.leader = sim.get_leader()
	_refresh_overlay()
	if sim.is_done() and not results_shown:
		results_shown = true
		_show_results()


## Runs the rest of the match at once (the "Ir ao fim" button) and lands on the final frame.
func skip_to_end() -> void:
	if sim == null or not sim.is_ready():
		return
	if sound:
		sound.stop()  # don't fire every skipped cue at once
	var guard := 0
	while not sim.is_done() and guard < 60 * 300:
		sim.step(1)
		guard += 1
		if guard % 30 == 0:
			_process_events()
	_process_events()
	view.prev = PackedFloat32Array()
	view.curr = sim.get_competitor_states()
	view.texts.clear()
	view.emotes.clear()
	acc = 0.0
	_advance(0.0)


func _process_events() -> void:
	var events: Array = sim.get_events_since(event_cursor)
	event_cursor += events.size()
	var comps: Array = cfg["competitors"]
	for e in events:
		if int(e["type"]) == SimC.Ev.LEAD_CHANGE:
			lead_changes += 1
		var a: int = e["a"]
		var b: int = e["b"]
		var tick: int = e["tick"]
		match int(e["type"]):
			SimC.Ev.PHASE_CHANGE:
				var p := int(e["extra"])
				if p == SimC.Phase.RUNNING or p == SimC.Phase.GREEN:
					go_flash = GO_FLASH_SECONDS
				if p == SimC.Phase.RUNNING or (p == SimC.Phase.GREEN and not go_done):
					go_done = true
					fx.spawn_confetti(tick, _arena_center(), 40, FxLayer.CONFETTI_COLORS, 1.4, 0.8)
				if p == SimC.Phase.RED:
					view.push_text("CONGELA!", _arena_center(), Color("#e5484d"), 110, 0.9)
			SimC.Ev.COLLISION:
				var v: float = e["value"]
				view.hit_until[a] = view.time + 0.5
				view.hit_until[b] = view.time + 0.5
				var at := (_tick_pos(a) + _tick_pos(b)) * 0.5
				var ex := int(e["extra"])
				if ex & 3 != 0 and v > 0.8:
					fx.spawn_impact(tick, at, 1.0 + clampf((v - 3.5) / 5.0, 0.0, 0.5), a * 31 + b)  # a dash landed
				elif ex & 12 != 0 and v > 0.8:
					fx.spawn_impact(tick, at, 0.45 + clampf((v - 2.0) / 6.0, 0.0, 0.35), a * 31 + b)  # a shove landed
				elif v > 3.5:
					fx.spawn_impact(tick, at, (v - 3.5) / 4.0, a * 31 + b)
				elif v > 1.5:
					fx.spawn_sparks(tick, at, a * 31 + b)
				if v > 3.5:
					var mid := (view.competitor_pos(a) + view.competitor_pos(b)) * 0.5
					view.push_text(tr(HIT_WORDS[int(e["tick"]) % HIT_WORDS.size()]), mid, Color("#ffd23f"), 50, 0.8)
			SimC.Ev.BUMP:
				view.hit_until[a] = view.time + 0.4
				if float(e["value"]) > 2.0:
					var kind: String = cfg["arena"]["obstacles"][b].get("kind", "wall") if b >= 0 else "wall"
					if kind == "bumper":
						fx.spawn_ring(tick, _tick_pos(a), Color("#FF7AC6"))
					var word := "BOING!" if kind == "bumper" else "PÁ!"
					view.push_text(word, view.competitor_pos(a), Color("#ff6b9a"), 44, 0.7)
			SimC.Ev.FROZEN:
				fx.spawn_freeze(tick, _tick_pos(a), a)
				view.push_text("CONGELOU!", view.competitor_pos(a), Color("#8fd8ff"), 52, 1.2)
				view.emote(a, "sweat", 1.2)
			SimC.Ev.ELIMINATED:
				var st: PackedFloat32Array = view.curr
				var frozen := st.size() > a * SimC.STRIDE + SimC.F_FROZEN and st[a * SimC.STRIDE + SimC.F_FROZEN] > 0.5
				if not frozen:
					view.push_text("FORA!", view.competitor_pos(a), Color("#ff8a8a"), 52, 1.0)
					var col := Color(comps[a].get("color", "#888888"))
					if cfg["mode"]["kind"] == "last_standing":
						# POOF where it lands, once the 0.7 s fall animation is over (42 ticks).
						fx.spawn_poof(tick + 42, _tick_pos(a), col, a)
					else:
						fx.spawn_poof(tick, _tick_pos(a), col, a)
					fx.spawn_ring(tick, _tick_pos(a), FxLayer.ERROR, 1.6, 0.3)
			SimC.Ev.FINISHED:
				var place := int(e["extra"])
				if place <= 3 and sim.get_phase() != SimC.Phase.CELEBRATION:
					view.push_text("%dº" % place, view.competitor_pos(a), Color("#ffd23f"), 64, 1.2)
			SimC.Ev.WINNER:
				view.emote(a, "star", 2.5)
				var wc := Color(comps[a].get("color", "#FFC531"))
				fx.spawn_confetti(tick, _tick_pos(a), 120, [wc, wc.lightened(0.35), Color("#FFC531"), Color("#FFF7EE")], 2.4, 1.0, a)
			SimC.Ev.DASH:
				var dir := Vector2(view.curr[a * SimC.STRIDE + SimC.F_VX], view.curr[a * SimC.STRIDE + SimC.F_VY])
				if b >= 0:
					dir = _tick_pos(b) - _tick_pos(a)
				fx.spawn_dash(tick, _tick_pos(a), dir, Color(comps[a].get("color", "#888888")), a)
			SimC.Ev.SHOVE:
				var sdir := _tick_pos(b) - _tick_pos(a) if b >= 0 else Vector2.UP
				fx.spawn_dash(tick, _tick_pos(a), sdir, Color(comps[a].get("color", "#888888")).lightened(0.3), a)
			SimC.Ev.BLOCK:
				view.hit_until[a] = view.time + 0.5
				fx.spawn_ring(tick, _tick_pos(a), Color("#FFC531"), 1.2, 0.35)
				view.push_text("FIRME!", view.competitor_pos(a), Color("#FFC531"), 50, 0.9)
			SimC.Ev.FEINT:
				view.push_text("FINTA!", view.competitor_pos(a), Color("#8fd8ff"), 40, 0.7)
			# Engine v5: how they deal with each other, shown without words.
			SimC.Ev.PUSH:
				var pdir := _tick_pos(b) - _tick_pos(a) if b >= 0 else Vector2.UP
				fx.spawn_dash(tick, _tick_pos(a), pdir, Color(comps[a].get("color", "#888888")).darkened(0.1), a + 7)
			SimC.Ev.GRUDGE, SimC.Ev.BETRAY:
				view.emote(a, "anger", 1.3)
			SimC.Ev.PROTECT, SimC.Ev.BEFRIEND:
				view.emote(a, "heart", 1.3)
			SimC.Ev.SEPARATE, SimC.Ev.SPARE:
				view.emote(a, "sweat", 1.1)
			SimC.Ev.TAUNT:
				view.emote(a, "star", 1.0)
			SimC.Ev.PANIC:
				view.emote(a, "shock", 0.8)
			SimC.Ev.MOURN:
				view.emote(a, "tear", 0.9)


func _hook_question() -> String:
	return tr(HOOK_QUESTIONS.get(String(cfg["mode"]["kind"]), "Quem vence?"))


## The countdown number fills the middle of the arena; "JÁ!" is smaller and sits in its top part.
func _set_big(text: String, go: bool) -> void:
	big_label.text = text
	big_label.label_settings.font_size = GO_FONT if go else COUNT_FONT
	big_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP if go else VERTICAL_ALIGNMENT_CENTER
	# Top-aligned, the label starts just inside the arena's top edge.
	big_label.offset_top = maxf(HEADER_H + top_inset, arena_holder.position.y + 24.0) if go else HEADER_H + top_inset
	big_label.visible = true


## Position on the event's own tick (no interpolation), so effects spawn at the same spot in the
## preview and in the video.
func _tick_pos(i: int) -> Vector2:
	var k := i * SimC.STRIDE
	var st: PackedFloat32Array = view.curr
	if i < 0 or st.size() <= k + 1:
		return _arena_center()
	return Vector2(st[k], st[k + 1])


func _arena_center() -> Vector2:
	return Vector2(cfg["arena"]["width"], cfg["arena"]["height"]) * 0.5


# ------------------------------------------------------------------ overlay
func _refresh_overlay() -> void:
	var phase: int = sim.get_phase()
	var left: float = sim.get_phase_seconds_left()
	var mode: String = cfg["mode"]["kind"]
	var bg := RB.GEMA
	var text := ""
	var elapsed := float(sim.get_tick()) / SimC.TICKS_PER_SECOND - float(cfg["mode"].get("countdown", 2.0))
	match phase:
		SimC.Phase.COUNTDOWN:
			text = _hook_question()
			bg = RB.ALGODAO
		SimC.Phase.GREEN:
			text = "Sinal verde: corre!"
			bg = RB.FOLHA
		SimC.Phase.RED:
			text = "Sinal vermelho: parou!"
			bg = RB.TOMATE
		SimC.Phase.RUNNING:
			if mode == "last_standing":
				var alive := 0
				var st: PackedFloat32Array = view.curr
				for i in range(st.size() / SimC.STRIDE):
					if int(st[i * SimC.STRIDE + SimC.F_STATUS]) == SimC.Status.ACTIVE:
						alive += 1
				var shrink := float(cfg["mode"].get("shrink_start", 12.0))
				text = ("Fase 2: encolheu! · %d em pé" % alive) if elapsed >= shrink else ("Fase 1 · %d em pé" % alive)
			else:
				text = "Valendo! · %d s" % int(maxf(elapsed, 0.0))
		SimC.Phase.CELEBRATION, SimC.Phase.DONE:
			var w: int = sim.get_winner()
			text = "%s venceu!" % String(cfg["competitors"][w]["name"]) if w >= 0 else "Fim de jogo"
			bg = RB.GEMA
	phase_label.text = text
	var sb: StyleBoxFlat = phase_panel.get_theme_stylebox("panel")
	sb.bg_color = bg

	if phase == SimC.Phase.COUNTDOWN:
		_set_big(str(int(ceil(left))), false)
	elif go_flash > 0.0:
		_set_big("JÁ!", true)
	else:
		big_label.visible = false

	var st: PackedFloat32Array = view.curr
	for i in range(roster_cards.size()):
		var k := i * SimC.STRIDE
		if st.size() <= k + SimC.F_PLACE:
			break
		var card: Avatar = roster_cards[i]
		var status := int(st[k + SimC.F_STATUS])
		var place := int(st[k + SimC.F_PLACE])
		var out := status == SimC.Status.ELIMINATED
		card.crossed = out
		card.expr = "ko" if out else ("alegria" if place == 1 or i == view.leader else "neutro")
		var badge: Label = card.get_meta("badge")
		badge.text = "%dº" % place if place > 0 and not out else ""
		if out and not bench_avatars.has(i):
			var a := Avatar.make(cfg["competitors"][i], 30, "ko")
			a.crossed = true
			bench_avatars[i] = a
			bench_row.add_child(a)
	bench_panel.visible = not bench_avatars.is_empty()


func _build_ui() -> void:
	# Rebuliço look (caderno "Simulação — assistir"): Berinjela night with stars, sticker banner,
	# roster of faces, phase sticker, the bench of who is out and the season/episode pill.
	var bg := ColorRect.new()
	bg.color = RB.INK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var stars := Control.new()
	stars.set_anchors_preset(Control.PRESET_FULL_RECT)
	stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var pts := []
	for i in 70:
		pts.append([Vector2(rng.randf(), rng.randf()), rng.randf_range(2.0, 5.0)])
	stars.draw.connect(func():
		for pt in pts:
			stars.draw_circle(pt[0] * stars.size, pt[1], Color(1, 1, 1, 0.45)))
	add_child(stars)

	arena_holder = Control.new()
	add_child(arena_holder)
	view = ArenaView.new()
	arena_holder.add_child(view)
	fx = FxLayer.new()
	view.add_child(fx)

	var header := VBoxContainer.new()
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_top = 150 + top_inset
	header.offset_left = 70
	header.offset_right = -70
	header.add_theme_constant_override("separation", 18)
	add_child(header)

	var banner := PanelContainer.new()
	var bsb := RB.box(RB.TOMATE, 30, 3, 4)
	RB.with_margins(bsb, 14, 4)
	banner.add_theme_stylebox_override("panel", bsb)
	banner.rotation = deg_to_rad(-2)
	title_label = _sticker_label(tr(cfg["title"]), 80, RB.ALGODAO, 18)
	banner.add_child(title_label)
	header.add_child(banner)
	subtitle_label = _sticker_label(tr(cfg["subtitle"]), 34, RB.GEMA, 10)
	subtitle_label.visible = str(cfg.get("subtitle", "")) != ""
	header.add_child(subtitle_label)

	var roster_panel := PanelContainer.new()
	var rsb := RB.flat(RB.ALGODAO, 999)
	rsb.border_color = RB.INK
	rsb.set_border_width_all(7)
	rsb.content_margin_left = 24
	rsb.content_margin_right = 24
	rsb.content_margin_top = 8
	rsb.content_margin_bottom = 8
	roster_panel.add_theme_stylebox_override("panel", rsb)
	roster_row = HBoxContainer.new()
	roster_row.alignment = BoxContainer.ALIGNMENT_CENTER
	roster_row.add_theme_constant_override("separation", 6)
	roster_panel.add_child(roster_row)
	header.add_child(roster_panel)
	var n: int = cfg["competitors"].size()
	var face := clampf(300.0 / maxf(n, 1), 22.0, 36.0)
	for c in cfg["competitors"]:
		var card := _roster_card(c, face)
		roster_row.add_child(card)
		roster_cards.append(card)

	var center := CenterContainer.new()
	header.add_child(center)
	phase_panel = PanelContainer.new()
	var sb := RB.box(RB.GEMA, 22, 2.5, 3)
	RB.with_margins(sb, 16, 2)
	phase_panel.add_theme_stylebox_override("panel", sb)
	phase_panel.rotation = deg_to_rad(2)
	center.add_child(phase_panel)
	phase_label = _sticker_label("", 46, RB.INK, 0)
	phase_panel.add_child(phase_label)

	var bottom := HBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 50
	bottom.offset_right = -50
	bottom.offset_top = -FOOTER_H + 10
	bottom.offset_bottom = -30
	bottom.add_theme_constant_override("separation", 20)
	add_child(bottom)
	bench_panel = PanelContainer.new()
	var bench_sb := RB.box(RB.ALGODAO, 18, 2.5, 3)
	RB.with_margins(bench_sb, 10, 4)
	bench_panel.add_theme_stylebox_override("panel", bench_sb)
	bench_row = HBoxContainer.new()
	bench_row.add_theme_constant_override("separation", 8)
	var bench_l := UI.title("Banco", 16)
	bench_l.autowrap_mode = TextServer.AUTOWRAP_OFF
	bench_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bench_row.add_child(bench_l)
	bench_panel.add_child(bench_row)
	bench_panel.visible = false
	bench_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bottom.add_child(bench_panel)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(fill)
	var pill := PanelContainer.new()
	var psb := RB.flat(RB.INK, 999)
	psb.border_color = RB.ALGODAO
	psb.set_border_width_all(5)
	RB.with_margins(psb, 12, 3)
	pill.add_theme_stylebox_override("panel", psb)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer_label = UI.label("", 13, 900, RB.ALGODAO, false)
	pill.add_child(footer_label)
	bottom.add_child(pill)

	big_label = _sticker_label("", 240, RB.ALGODAO, 40)
	big_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	big_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(big_label)

	controls = HBoxContainer.new()
	controls.set_anchors_preset(Control.PRESET_TOP_WIDE)
	controls.offset_top = 8
	controls.offset_left = 16
	controls.offset_right = -16
	controls.add_theme_constant_override("separation", 10)
	add_child(controls)
	controls.add_child(_small_button(tr("Menu"), func(): get_tree().change_scene_to_file("res://scenes/menu.tscn")))
	controls.add_child(_small_button(tr("Restart"), _start))
	pause_button = _small_button(tr("Pause"), _toggle_pause)
	controls.add_child(pause_button)
	speed_button = _small_button("1x", _cycle_speed)
	controls.add_child(speed_button)
	controls.add_child(_small_button(tr("Clean mode"), _toggle_clean))
	controls.add_child(_small_button(tr("Export video"), _export_video))


func _footer_text() -> String:
	if cfg.has("episode"):
		return "Temporada %d · Episódio %d" % [int(cfg.get("season", 1)), int(cfg["episode"])]
	return "Partida nº %d" % int(cfg["seed"])


## Lilita One with the sticker outline.
func _sticker_label(text: String, size_px: int, color: Color, outline: int) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ls := LabelSettings.new()
	ls.font = RB.display_font()
	ls.font_size = size_px
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = RB.INK
	l.label_settings = ls
	return l


func _layout() -> void:
	var w: float = cfg["arena"]["width"]
	var h: float = cfg["arena"]["height"]
	var avail := Vector2(size.x - SIDE_MARGIN * 2, size.y - HEADER_H - top_inset - FOOTER_H)
	view.ppm = minf(avail.x / w, avail.y / h)
	var arena_px := Vector2(w, h) * view.ppm
	arena_holder.position = Vector2((size.x - arena_px.x) * 0.5, HEADER_H + top_inset + (avail.y - arena_px.y) * 0.5)
	big_label.offset_top = HEADER_H + top_inset
	big_label.offset_bottom = -FOOTER_H


func _toggle_pause() -> void:
	paused = not paused
	pause_button.text = tr("Resume") if paused else tr("Pause")


func _cycle_speed() -> void:
	speed = {1.0: 2.0, 2.0: 0.5, 0.5: 1.0}.get(speed, 1.0)
	speed_button.text = ("%sx" % speed).replace(".0x", "x")


func _export_video() -> void:
	# The sim is deterministic, so the exporter replays exactly this match from its config.
	Game.config = cfg
	get_tree().change_scene_to_file("res://scenes/export.tscn")


func _toggle_clean() -> void:
	# Hides the buttons so the phone's screen recorder captures only the video frame.
	clean_mode = not clean_mode
	controls.modulate.a = 0.0 if clean_mode else 1.0


func _gui_input(event: InputEvent) -> void:
	if clean_mode and event is InputEventScreenTouch and event.pressed and event.double_tap:
		_toggle_clean()


func _show_results() -> void:
	if embedded:
		finished.emit(sim.get_ranking())
		return
	results = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(RB.INK, 0.94)
	sb.border_color = RB.ALGODAO
	sb.set_border_width_all(6)
	sb.set_corner_radius_all(36)
	sb.content_margin_left = 50
	sb.content_margin_right = 50
	sb.content_margin_top = 40
	sb.content_margin_bottom = 40
	results.add_theme_stylebox_override("panel", sb)
	results.set_anchors_preset(Control.PRESET_CENTER)
	results.custom_minimum_size = Vector2(820, 0)
	add_child(results)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	results.add_child(col)
	col.add_child(_label("RESULTADO", 60, RB.GEMA, 8))
	var ranking: PackedInt32Array = sim.get_ranking()
	var st: PackedFloat32Array = view.curr
	for idx in ranking:
		var c: Dictionary = cfg["competitors"][idx]
		var frozen := st[idx * SimC.STRIDE + SimC.F_FROZEN] > 0.5
		var place := int(st[idx * SimC.STRIDE + SimC.F_PLACE])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 18)
		row.add_child(_label("%dº" % place, 42, Color.WHITE, 0, HORIZONTAL_ALIGNMENT_RIGHT, 110))
		var dot := ColorRect.new()
		dot.color = Color(c["color"])
		dot.custom_minimum_size = Vector2(40, 40)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		row.add_child(_label(c["name"] + ("  (congelou)" if frozen else ""), 42, Color.WHITE, 0, HORIZONTAL_ALIGNMENT_LEFT))
		col.add_child(row)
	col.add_child(_label("emoção %d/100" % int(sim.get_excitement()), 30, RB.OFF, 0))

	if not export_mode:
		var buttons := HBoxContainer.new()
		buttons.alignment = BoxContainer.ALIGNMENT_CENTER
		buttons.add_theme_constant_override("separation", 16)
		buttons.add_child(_small_button(tr("Rematch"), _start, 38))
		buttons.add_child(_small_button(tr("New seed"), _new_seed, 38))
		buttons.add_child(_small_button(tr("Video"), _export_video, 38))
		buttons.add_child(_small_button(tr("Menu"), func(): get_tree().change_scene_to_file("res://scenes/menu.tscn"), 38))
		col.add_child(buttons)
	results.position = (size - results.get_combined_minimum_size()) * 0.5


func _new_seed() -> void:
	cfg["seed"] = Game.random_seed()
	Game.match_seed = cfg["seed"]
	_start()


# ------------------------------------------------------------------ helpers
func _roster_card(c: Dictionary, face := 34.0) -> Control:
	var a := Avatar.make({"shape": c.get("look", _look(c)), "color": c.get("color", "#FFC531")}, face)
	a.tooltip_text = c.get("name", "")
	var badge := _sticker_label("", 26, RB.GEMA, 8)
	badge.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	badge.position = Vector2(RB.px(face) * 0.5 - 30, RB.px(face) - 30)
	badge.size = Vector2(60, 34)
	a.add_child(badge)
	a.set_meta("badge", badge)
	return a


static func _look(c: Dictionary) -> String:
	return {"box": "quadrado", "triangle": "triangulo"}.get(c.get("shape", "circle"), "circulo")


func _small_button(text: String, cb: Callable, font := 28) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", font)
	b.pressed.connect(cb)
	return b


func _label(text: String, size_px: int, color: Color, outline: int, align := HORIZONTAL_ALIGNMENT_CENTER, min_w := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	var ls := LabelSettings.new()
	ls.font_size = size_px
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = Color("#1b1a27")
	l.label_settings = ls
	if min_w > 0:
		l.custom_minimum_size = Vector2(min_w, 0)
	return l
