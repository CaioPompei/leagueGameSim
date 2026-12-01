extends Screen
## Achar a melhor: simulates N matches with this roster/mode/arena and ranks them by the
## excitement index, explained in facts ("final por 0,3 s"), not just a score. Each one can be
## watched before choosing. While searching it shows the loading state (progress with number and
## estimated time, skeleton rows, and a clear way out keeping the current match).

const BATCH := 50
const PER_FRAME := 2

var _cfg: Dictionary
var _base_seed := 0
var _done := 0
var _target := BATCH
var _results: Array = []
var _started_ms := 0
var _searching := false
var _selected := 0
var _top: Array = []
var _bar: Widgets.Bar
var _count_l: Label
var _eta_l: Label
var _sim


func build() -> void:
	set_top("Achar a melhor", "back", [UI.icon_button("info", "Como funciona o índice de emoção", func():
		toast("Contamos viradas, eliminações, quase-quedas e o quão apertado foi o final."))])
	_cfg = Flow.config()
	_sim = Game.new_sim()
	_base_seed = Flow.rng.randi_range(1, 9000)
	_start_search()


func _start_search() -> void:
	_searching = true
	_started_ms = Time.get_ticks_msec()
	_clear()
	body.add_child(UI.title("Procurando a melhor…", 24))
	body.add_child(UI.label("Cada partida leva uns 0,2 s. Você pode cancelar e ficar com a atual.", 14, 700, RB.LILAS))
	var faces := HBoxContainer.new()
	for id in Flow.draft["roster"]:
		var a := Avatar.make(Repo.competitor(id), 36, "esforco")
		a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		faces.add_child(a)
	body.add_child(faces)
	var pv := UI.vbox(4)
	_bar = Widgets.Bar.new()
	_bar.height_px = 16
	_bar.custom_minimum_size.y = RB.px(18)
	pv.add_child(_bar)
	var row := UI.hbox()
	_count_l = UI.label("", 14, 800, RB.INK, false)
	_count_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_count_l)
	_eta_l = UI.label("", 13, 700, RB.LILAS, false)
	row.add_child(_eta_l)
	pv.add_child(row)
	body.add_child(pv)
	for i in 3:
		body.add_child(_skeleton())
	set_bottom([UI.secondary("Cancelar e manter a atual", func(): Nav.back())])


func _skeleton() -> Control:
	var d := Widgets.DashedPanel.new()
	d.custom_minimum_size.y = RB.px(100)
	var h := UI.hbox(14)
	var block := Panel.new()
	block.add_theme_stylebox_override("panel", RB.flat(RB.AREIA, 12))
	block.custom_minimum_size = Vector2(RB.px(64), RB.px(76))
	h.add_child(block)
	var v := UI.vbox(10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	for w in [0.6, 1.0, 0.8]:
		var line := Panel.new()
		line.add_theme_stylebox_override("panel", RB.flat(RB.AREIA, 999))
		line.custom_minimum_size = Vector2(RB.px(200 * w), RB.px(12))
		line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(line)
	h.add_child(v)
	d.add_child(h)
	return d


func _process(_delta: float) -> void:
	if not _searching or _sim == null:
		return
	for i in PER_FRAME:
		if _done >= _target:
			break
		var n := mini(1, _target - _done)
		_results.append_array(_sim.rank_seeds(_cfg, _base_seed + _done, n))
		_done += n
	_bar.set_value(float(_done) / _target)
	_count_l.text = "%d de %d partidas" % [_done, _target]
	var el := (Time.get_ticks_msec() - _started_ms) / 1000.0
	var eta := el / maxf(_done, 1) * (_target - _done)
	_eta_l.text = "~%d s" % int(ceil(eta))
	if _done >= _target:
		_searching = false
		_show_results(el)


func _show_results(elapsed: float) -> void:
	_results.sort_custom(func(a, b): return float(a["excitement"]) > float(b["excitement"]))
	_top = []
	for r in _results.slice(0, 3):
		var rr: Dictionary = r.duplicate()
		rr["facts"] = _facts(int(r["seed"]))
		_top.append(rr)
	_selected = 0
	_render(elapsed)


func _render(elapsed := 0.0) -> void:
	_clear()
	body.add_child(UI.title("As 3 mais emocionantes", 24))
	body.add_child(UI.label("Simulamos %d partidas com este elenco e ordenamos pelo índice de emoção." % _done, 14, 700, RB.LILAS))
	var ok := UI.hbox(6)
	ok.add_child(UI.icon("check", 16, RB.FOLHA))
	ok.add_child(UI.label("%d de %d simuladas%s" % [_done, _target, (" em %d s" % int(ceil(elapsed))) if elapsed > 0 else ""], 14, 800, RB.INK, false))
	body.add_child(ok)
	for i in _top.size():
		body.add_child(_result_card(i))
	var more := UI.button("Simular mais %d" % BATCH, "TextLink", "plus")
	more.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	more.pressed.connect(func():
		_target += BATCH
		_start_search())
	body.add_child(more)
	if not _top.is_empty():
		set_bottom([UI.primary("Usar a partida nº %d" % int(_top[_selected]["seed"]), _use)])


func _result_card(i: int) -> Control:
	var r: Dictionary = _top[i]
	var h := UI.hbox(12)
	var thumb_box := Control.new()
	thumb_box.custom_minimum_size = Vector2(RB.px(64), RB.px(84))
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", RB.box(RB.BRANCO, 10, 2.5, 0))
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(ArenaThumb.make(Repo.arena(Flow.draft["arena_id"]), 80))
	thumb_box.add_child(frame)
	var badge := PanelContainer.new()
	var bsb := RB.flat(RB.GEMA, 999)
	bsb.border_color = RB.INK
	bsb.set_border_width_all(RB.pxi(2))
	badge.add_theme_stylebox_override("panel", bsb)
	badge.custom_minimum_size = Vector2(RB.px(26), RB.px(26))
	var bl := UI.label(str(i + 1), 13, 900, RB.INK, false)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	badge.position = Vector2(-RB.px(6), -RB.px(6))
	thumb_box.add_child(badge)
	h.add_child(thumb_box)
	var v := UI.vbox(4)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var top := UI.hbox(8)
	var nl := UI.label("Partida nº %d" % int(r["seed"]), 15, 900, RB.INK, false)
	nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nl)
	top.add_child(UI.title(str(int(r["excitement"])), 22))
	v.add_child(top)
	var bar := Widgets.Bar.new()
	bar.value = clampf(float(r["excitement"]) / 100.0, 0, 1)
	bar.height_px = 10
	bar.custom_minimum_size.y = RB.px(12)
	v.add_child(bar)
	for f in r["facts"]:
		var fr := UI.hbox(6)
		fr.add_child(UI.icon("check", 13))
		var fl := UI.label(f, 13, 800)
		fl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fr.add_child(fl)
		v.add_child(fr)
	h.add_child(v)
	var play := UI.icon_button("play", "Assistir a partida nº %d" % int(r["seed"]), _watch.bind(int(r["seed"])), RB.BRANCO, 48)
	h.add_child(play)
	var card := UI.tap_card(h, RB.GEMA_CLARA if i == _selected else RB.BRANCO, func():
		_selected = i
		_render(), "Escolher a partida nº %d" % int(r["seed"]))
	return card


## Facts that explain the score, measured by replaying the match headless.
func _facts(match_seed: int) -> Array:
	var cfg := _cfg.duplicate(true)
	cfg["seed"] = match_seed
	var sim = Game.new_sim()
	if sim == null or not sim.setup(cfg):
		return []
	var guard := 0
	while not sim.is_done() and guard < 60 * 300:
		sim.step(60)
		guard += 60
	var leads := 0
	var finishes: Array = []
	var outs: Array = []
	for e in sim.get_events_since(0):
		match int(e["type"]):
			SimC.Ev.LEAD_CHANGE: leads += 1
			SimC.Ev.FINISHED: finishes.append(float(e["tick"]) / SimC.TICKS_PER_SECOND)
			SimC.Ev.ELIMINATED, SimC.Ev.FROZEN: outs.append(float(e["tick"]) / SimC.TICKS_PER_SECOND)
	var facts := []
	if leads > 0:
		facts.append("%d %s de liderança" % [leads, "troca" if leads == 1 else "trocas"])
	if finishes.size() >= 2:
		facts.append("Final decidido por %s s" % String.num(finishes[1] - finishes[0], 1).replace(".", ","))
	var streak := 1
	var best := 1
	for k in range(1, outs.size()):
		streak = streak + 1 if outs[k] - outs[k - 1] < 3.0 else 1
		best = maxi(best, streak)
	if best >= 2:
		facts.append("%d eliminações seguidas" % best)
	elif outs.size() > 0:
		facts.append("%d %s" % [outs.size(), "eliminação" if outs.size() == 1 else "eliminações"])
	if facts.is_empty():
		facts.append("Partida de %d s" % int(float(sim.get_tick()) / SimC.TICKS_PER_SECOND))
	return facts.slice(0, 3)


func _watch(match_seed: int) -> void:
	var layer := ColorRect.new()
	layer.color = Color(RB.INK, 0.92)
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(layer)
	var v := UI.vbox(12)
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = RB.px(16)
	v.offset_right = -RB.px(16)
	v.offset_top = RB.px(_safe_top() + 8)
	v.offset_bottom = -RB.px(20)
	var top := UI.hbox(10)
	top.add_child(UI.icon_button("close", "Fechar a prévia", func(): layer.queue_free()))
	top.add_child(UI.title("Partida nº %d" % match_seed, 22, RB.ALGODAO))
	v.add_child(top)
	var pv := MatchPreview.new()
	pv.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(pv)
	var cfg := _cfg.duplicate(true)
	cfg["seed"] = match_seed
	pv.setup(cfg)
	pv.set_playing(true)
	v.add_child(UI.primary("Usar esta partida", func():
		Flow.draft["seed"] = match_seed
		Nav.back()))
	layer.add_child(v)


func _use() -> void:
	Flow.draft["seed"] = int(_top[_selected]["seed"])
	Nav.back()


func _clear() -> void:
	for c in body.get_children():
		c.queue_free()


func shot_ready() -> void:
	if params.get("loading"):
		await get_tree().create_timer(0.4).timeout
		return
	while _searching:
		await get_tree().process_frame
	await get_tree().create_timer(0.3).timeout
