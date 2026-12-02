extends SceneTree
## Headless test of the content API (ContentLibrary + ArenaSim.setup_match). Run with:
##   godot --headless --path app --script res://tests/content_test.gd
## The demo match hashes must equal the content:<match> lines in sim-core/tests/golden_hashes.txt.

const GOLDEN := {
	"demo_race": "c184ed270bff05b8",
	"demo_last_standing": "32afde8d0b618f2c",
	"demo_red_light": "0db26caa6e0b8127",
}

var failures := 0


func check(cond: bool, what: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL " + what)
		print("FAIL ", what)


func play(sim: RefCounted) -> void:
	var guard := 0
	while not sim.is_done() and guard < 60 * 300:
		sim.step(60)
		guard += 60


func _initialize() -> void:
	if not ClassDB.class_exists("ContentLibrary"):
		push_error("ContentLibrary did not load")
		quit(1)
		return
	var lib: RefCounted = ClassDB.instantiate("ContentLibrary")
	var loaded: int = lib.load_folder("res://content")
	print("loaded %d documents, %d problem(s)" % [loaded, lib.get_errors().size()])
	for e in lib.get_errors():
		print("  ", e)
	check(loaded >= 20 and lib.get_errors().is_empty(), "built-in content loads cleanly")

	var competitors: Array = lib.list("competitor")
	check(competitors.size() == 8, "8 competitors")
	check(competitors[0]["ref"] == "blue@1" and competitors[0]["name"] == "Blue", "list is sorted by id")
	check(lib.get_item("competitor", "red")["look"]["color"] == "#e5484d", "get_item by latest version")
	check(lib.get_item("arena", "nope@1").is_empty(), "missing item is an empty Dictionary")

	# Arenas and modes
	check(Array(lib.missing_pieces("ringue@1", "race@1")) == ["spawn", "finish"], "ringue lacks spawn and finish for a race")
	check(Array(lib.compatible_modes("arena_mista")) == ["last_standing", "race", "red_light"], "arena_mista hosts every mode")
	check(Array(lib.arenas_for_mode("race")) == ["arena_mista@1", "campo_aberto@1", "pista_maluca@1"], "arenas for the race")

	# Validation for editors
	var bad := {"schemaVersion": 1, "type": "competitor", "id": "X", "version": 1, "name": ""}
	var errors: PackedStringArray = lib.validate(bad)
	check(errors.size() >= 3, "invalid competitor reports its problems (%s)" % ", ".join(errors))

	# Demo matches: through setup_match and through resolve_match + setup, same hash.
	for m in lib.list("match"):
		var doc: Dictionary = m["doc"]
		var a: RefCounted = ClassDB.instantiate("ArenaSim")
		check(a.setup_match(lib, doc), "setup_match " + m["id"])
		play(a)
		var cfg: Dictionary = lib.resolve_match(doc)
		check(cfg["errors"].is_empty(), "resolve_match " + m["id"])
		var b: RefCounted = ClassDB.instantiate("ArenaSim")
		check(b.setup(cfg), "setup from resolved config " + m["id"])
		play(b)
		var result: Dictionary = a.get_result()
		print("%-20s ticks=%d winner=%s hash=%s" % [m["id"], result["ticks"], cfg["competitors"][result["winner"]]["name"], result["stateHash"]])
		check(result["stateHash"] == GOLDEN[m["id"]], m["id"] + " matches the golden hash")
		check(b.get_state_hash() == result["stateHash"], m["id"] + " same hash through resolve_match")
		doc["result"] = result
		check(lib.validate(doc).is_empty(), m["id"] + " with its result is still a valid Match")

	# New match from the picker, with a player override.
	var made: Dictionary = lib.make_match("race", "campo_aberto", PackedStringArray(["red", "blue", "green"]), 99, "picked")
	made["params"] = {"maxSeconds": 45}
	var resolved: Dictionary = lib.resolve_match(made)
	check(resolved["errors"].is_empty() and resolved["mode"]["max_seconds"] == 45.0, "make_match + override")
	made["params"] = {"maxSeconds": 999}
	check(not lib.resolve_match(made)["errors"].is_empty(), "override outside the exposed limits is refused")

	var text: String = lib.to_json(lib.get_item("arena", "ringue@1"))
	check(lib.parse_json(text) == lib.get_item("arena", "ringue@1"), "to_json / parse_json round trip")
	check(lib.get_schema("arena").contains("\"supportedModes\""), "schemas are available")

	print("%d failure(s)" % failures)
	quit(1 if failures > 0 else 0)
