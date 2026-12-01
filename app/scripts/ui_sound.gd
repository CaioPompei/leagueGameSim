class_name UiSound
extends Node
## Interface sounds (Rebuliço kit): a plastic tick on every button press, plus confirm and error
## for screens to call. Installed once by the Game autoload; it hooks every BaseButton that
## enters the tree, so screens get the tap sound without any code of their own.
##   UiSound.play("ui_confirm")   # or "ui_error", "ui_tap"

const GROUPS := ["ui_tap", "ui_confirm", "ui_error"]
const VOLUME_DB := -8.0

static var _instance: UiSound
var streams := {}
var players: Array[AudioStreamPlayer] = []
var next := 0
var count := 0


static func install(host: Node) -> void:
	if _instance:
		return
	_instance = UiSound.new()
	host.add_child(_instance)


static func play(group: String) -> void:
	if _instance:
		_instance._play(group)


func _ready() -> void:
	for i in range(3):
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	var bank: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://audio/bank.json"))
	if bank is Dictionary:
		for g in GROUPS:
			var list: Array = []
			for rel in bank["groups"].get(g, []):
				var s := AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes("res://audio".path_join(rel)))
				if s:
					list.append(s)
			streams[g] = list
	get_tree().node_added.connect(_on_node_added)


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.pressed.is_connected(_on_button):
		n.pressed.connect(_on_button)


func _on_button() -> void:
	_play("ui_tap")


func _play(group: String) -> void:
	var list: Array = streams.get(group, [])
	if list.is_empty():
		return
	var p := players[next]
	next = (next + 1) % players.size()
	p.stream = list[count % list.size()]
	count += 1
	p.volume_db = VOLUME_DB
	p.play()
