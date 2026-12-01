extends Node
## Autoload "Flow": the match being put together. One `draft` is shared by the Studio
## (Elenco -> Modo -> Arena -> Vídeo) and the Simulação, so "Ir para o Studio" carries the same
## match (roster, mode, arena and seed) straight to step 4.

const STEP_SCREENS := ["", "elenco_escolher", "modo_escolher", "arena_escolher", "video_previa"]
const TITLES := ["A Grande Fuga", "Quem Cai, Sai", "Rebuliço Geral", "Corrida do Confete", "Ninguém Segura", "O Último Suspiro", "Empurra-Empurra", "Fuzuê na Pista"]

var draft: Dictionary = {}
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	rng.randomize()
	_fresh()


func _fresh() -> void:
	var mode_id: String = Repo.stats.get("last_mode", "race")
	var s := Repo.suggest(mode_id, rng)
	draft = {
		"roster": s["roster"], "mode_id": mode_id, "params": Repo.mode_defaults(mode_id),
		"arena_id": s["arena_id"], "seed": random_seed(), "from_sim": false,
		"visual": default_visual(),
	}


func default_visual() -> Dictionary:
	return {
		"title": TITLES[rng.randi_range(0, TITLES.size() - 1)], "subtitle": "",
		"season": int(Repo.stats.get("season", 1)), "episode": int(Repo.stats.get("episode", 0)) + 1,
		"music": 0, "bubbles": false, "slowmo": true, "zoom": true, "watermark": true,
	}


func random_seed() -> int:
	return rng.randi_range(1, 9999)


# ------------------------------------------------------------------ Studio
## "Criar um vídeo": starts a new episode with the most used roster and the last mode.
func start_studio() -> void:
	var keep_visual: Dictionary = draft.get("visual", {})
	_fresh()
	if not keep_visual.is_empty():
		draft["visual"]["music"] = keep_visual.get("music", 0)
	draft["roster"] = most_used(6)
	Nav.go("elenco_escolher")


## "Fazer o ep. N": same roster, mode and arena, new seed, next episode number.
func next_episode() -> void:
	var v: Dictionary = draft.get("visual", default_visual())
	draft["seed"] = random_seed()
	draft["from_sim"] = false
	v["episode"] = int(Repo.stats.get("episode", 0)) + 1
	draft["visual"] = v
	Nav.reset("inicio")
	Nav.go("video_previa")


func most_used(n: int) -> Array:
	var pool := Repo.competitors()
	pool.sort_custom(func(a, b): return int(a.get("uses", 0)) > int(b.get("uses", 0)))
	var out := []
	for c in pool.slice(0, mini(n, pool.size())):
		out.append(c["id"])
	return out


## Taps on a done step of the step bar go back to it.
func go_step(step: int) -> void:
	var name: String = STEP_SCREENS[step]
	for e in Nav.stack:
		if e["name"] == name:
			Nav.back_to(name)
			return
	Nav.go(name)


func set_mode(mode_id: String) -> void:
	if draft["mode_id"] != mode_id:
		draft["mode_id"] = mode_id
		draft["params"] = Repo.mode_defaults(mode_id)
	var a := Repo.arena(draft["arena_id"])
	if a.is_empty() or not Repo.arena_fit(a, mode_id)["ok"]:
		var last: Dictionary = Repo.stats.get("last_arena", {})
		var fits := Repo.arenas_for_mode(mode_id)
		draft["arena_id"] = last.get(mode_id, fits[0]["id"] if not fits.is_empty() else "")
		if not Repo.arena_fit(Repo.arena(draft["arena_id"]), mode_id)["ok"] and not fits.is_empty():
			draft["arena_id"] = fits[0]["id"]


## Sim config for the draft (what the match screens and the exporter play).
func config() -> Dictionary:
	var v: Dictionary = draft.get("visual", {})
	var cfg := Repo.build_config(draft["roster"], draft["mode_id"], draft["params"], draft["arena_id"], int(draft["seed"]),
		v.get("title", ""), v.get("subtitle", ""))
	cfg["season"] = v.get("season", 1)
	cfg["episode"] = v.get("episode", 1)
	cfg["trash_talk"] = v.get("bubbles", false)
	return cfg


## Hands the draft to the legacy Game autoload so match.tscn / export.tscn play it.
func push_to_game() -> Dictionary:
	var cfg := config()
	Game.config = cfg
	Game.match_seed = int(draft["seed"])
	Game.mode_id = draft["mode_id"]
	Game.count = cfg["competitors"].size()
	return cfg


func remember_choices() -> void:
	Repo.stats["last_mode"] = draft["mode_id"]
	var la: Dictionary = Repo.stats.get("last_arena", {})
	la[draft["mode_id"]] = draft["arena_id"]
	Repo.stats["last_arena"] = la
	Repo.save()


# ------------------------------------------------------------------ Simulação
## A ready-to-watch pick. mode_id "" = Surpreenda-me (random mode).
func suggest_sim(mode_id := "") -> void:
	var mid := mode_id
	if mid == "":
		var ms := Repo.modes()
		mid = ms[rng.randi_range(0, ms.size() - 1)]["id"]
	var s := Repo.suggest(mid, rng)
	draft = {
		"roster": s["roster"], "mode_id": mid, "params": Repo.mode_defaults(mid),
		"arena_id": s["arena_id"], "seed": random_seed(), "from_sim": true,
		"visual": default_visual(),
	}


## "Ir para o Studio" from the result: same match, opens on step 4 with steps 1-3 done.
func simulation_to_studio() -> void:
	draft["from_sim"] = true
	Nav.reset("inicio")
	Nav.go("video_previa", {"from_sim": true})
