extends Node
## Autoload "Nav": a stack of screens inside the app root. Screens live in res://ui/screens/ and
## are addressed by file name ("inicio", "simulacao_escolher", ...).

signal screen_changed(name: String)

var root: Control
var stack: Array = []   # [{name, params}]
var current: Screen


func attach(r: Control) -> void:
	root = r


func go(name: String, params := {}) -> void:
	stack.append({"name": name, "params": params})
	_show()


func replace(name: String, params := {}) -> void:
	if not stack.is_empty():
		stack.pop_back()
	go(name, params)


## Clears the stack and opens a screen (tabs, "Início").
func reset(name: String, params := {}) -> void:
	stack.clear()
	go(name, params)


func tab(name: String) -> void:
	if current and stack.size() == 1 and stack[0]["name"] == name:
		return
	reset(name)


func back() -> void:
	if current and current.on_back():
		return
	if stack.size() <= 1:
		if stack.is_empty() or stack[0]["name"] != "inicio":
			reset("inicio")
		return
	stack.pop_back()
	_show()


## Goes back to the closest screen with this name, dropping the ones above it.
func back_to(name: String, params := {}) -> void:
	for i in range(stack.size() - 1, -1, -1):
		if stack[i]["name"] == name:
			stack.resize(i + 1)
			if not params.is_empty():
				stack[i]["params"] = params
			_show()
			return
	go(name, params)


func current_name() -> String:
	return stack[-1]["name"] if not stack.is_empty() else ""


func _show() -> void:
	if root == null:
		return
	var entry: Dictionary = stack[-1]
	var script: Script = load("res://ui/screens/%s.gd" % entry["name"])
	var s: Screen = script.new()
	s.name = entry["name"]
	s.params = entry["params"]
	if is_instance_valid(current):
		current.queue_free()
	current = s
	root.add_child(s)
	screen_changed.emit(entry["name"])


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		back()
		get_viewport().set_input_as_handled()
