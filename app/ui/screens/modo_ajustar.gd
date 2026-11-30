extends Screen
## Ajustar regras: the mode's five parameters. The yellow rules card rewrites its sentence on every
## change; that sentence is what goes into the video. "Restaurar padrão" is always at hand and can
## be undone from the toast. params: {mode_id}

var _mode: Dictionary
var _vals: Dictionary
var _rules: Label
var _form: VBoxContainer


func build() -> void:
	var mid := str(params.get("mode_id", Flow.draft.get("mode_id", "race")))
	_mode = Repo.mode(mid)
	_vals = Repo.mode_defaults(mid)
	if str(Flow.draft.get("mode_id", "")) == mid:
		_vals.merge(Flow.draft.get("params", {}), true)
	set_top(_mode["name"], "back")

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", RB.with_margins(RB.box(RB.GEMA, 18, 3, 5), 16, 14))
	var cv := UI.vbox(6)
	var head := UI.hbox(6)
	head.add_child(UI.icon("eye", 15, RB.INK))
	head.add_child(UI.label("Regras do episódio", 13, 900, RB.INK, false))
	cv.add_child(head)
	_rules = UI.title("", 22)
	cv.add_child(_rules)
	card.add_child(cv)
	body.add_child(card)

	_form = UI.vbox(18)
	body.add_child(_form)
	_build_form()
	set_bottom([UI.primary("Aplicar e escolher a arena", _apply)])


func _build_form() -> void:
	for c in _form.get_children():
		c.queue_free()
	for p in _mode["params"]:
		_form.add_child(_control(p))
	var reset := UI.button("Restaurar padrão", "TextLink", "undo")
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	reset.pressed.connect(_restore)
	_form.add_child(reset)
	_update()


func _control(p: Dictionary) -> Control:
	var key: String = p["key"]
	match str(p["type"]):
		"stepper":
			return UI.stepper_row(p["label"], int(_vals[key]), int(p["min"]), int(p["max"]), func(v): _set_value(key, v))
		"toggle":
			return UI.toggle_row(p["label"], str(p.get("desc", "")), bool(_vals[key]), func(on): _set_value(key, on))
		_:
			var opts: Array = p["options"]
			var labels: Array = p.get("labels", [])
			if labels.is_empty():
				for o in opts:
					labels.append("%s%s" % [o, p.get("suffix", "")])
			var v := UI.vbox(6)
			v.add_child(UI.label(p["label"], 15, 800))
			v.add_child(UI.segmented(labels, maxi(0, opts.find(_vals[key])), func(i): _set_value(key, opts[i])))
			return v


func _set_value(key: String, value) -> void:
	_vals[key] = value
	_update()


func _update() -> void:
	_rules.text = Repo.rules_sentence(_mode["id"], _vals)


func _restore() -> void:
	var before := _vals.duplicate()
	_vals = Repo.mode_defaults(_mode["id"])
	_build_form()
	toast("Regras de volta ao padrão", "Desfazer", func():
		_vals = before
		_build_form())


func _apply() -> void:
	Flow.set_mode(_mode["id"])
	Flow.draft["params"] = _vals.duplicate()
	Nav.go("arena_escolher")
