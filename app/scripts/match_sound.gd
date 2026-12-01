class_name MatchSound
extends Node
## Plays a match's sound live, while it runs on screen.
##
## The sound plan comes from the same C++ planner the video exporter mixes offline (MatchAudio,
## extension/src/audio_plan.cpp): same effects, same takes and pitches, same ticks, same music
## stems and fades. Only the playback differs: here AudioStreamPlayers are triggered as the sim
## reaches each tick (so speed changes and pauses follow the match), while the export mixes every
## sample offline and puts it in the MP4 with sample-exact timing.
##
## Usage (match.gd): setup(cfg) on start, update(sim) after stepping, set_paused(), stop().

const SFX_VOICES := 12
const MUSIC_DB := -6.0          # music under the effects, like the exported mix
const PREVIEW_DB := -2.0        # a little headroom for the device's own mixer
const DUCK_IN := 0.02
const DUCK_OUT := 0.15
const LAYERS := ["music_pre", "music_base", "music_tension", "music_climax"]
const LAYER_BUS := 4

static var _streams := {}       # group -> Array[AudioStreamWAV], loaded once per app run

var planner: RefCounted
var sfx: Array[AudioStreamPlayer] = []
var music: Array[AudioStreamPlayer] = []
var next_voice := 0
var event_cursor := 0
var tick := 0
var pending: Array = []         # cues not due yet, sorted by tick
var music_cues: Array = []      # {sample, layer, gain, fade}
var ducks: Array = []
var ramps: Array = []           # per layer + bus: {from, to, start (s), len (s)}
var music_started := false
var music_origin := -1
var enabled := false


func _ready() -> void:
	for i in range(SFX_VOICES):
		var p := AudioStreamPlayer.new()
		add_child(p)
		sfx.append(p)
	for i in range(LAYERS.size()):
		var p := AudioStreamPlayer.new()
		p.volume_db = -80.0
		add_child(p)
		music.append(p)


## Returns false (and stays silent) when the extension or the clips are missing.
func setup(cfg: Dictionary) -> bool:
	stop()
	enabled = false
	if not ClassDB.class_exists("MatchAudio"):
		push_warning("MatchSound: MatchAudio missing from the extension, no sound")
		return false
	planner = ClassDB.instantiate("MatchAudio")
	if not planner.load_bank("res://audio/bank.json"):
		push_warning("MatchSound: %s" % planner.get_last_error())
		return false
	if _streams.is_empty():
		_load_streams()
	for i in range(LAYERS.size()):
		var list: Array = _streams.get(LAYERS[i], [])
		music[i].stream = list[0] if not list.is_empty() else null
		music[i].volume_db = -80.0
	ramps.clear()
	for i in range(LAYER_BUS + 1):
		ramps.append({"from": 0.0, "to": 0.0, "start": 0.0, "len": 0.0})
	if not _streams.has("hit_light"):
		push_warning("MatchSound: clips missing from res://audio")
		return false
	planner.begin_live(cfg)
	event_cursor = 0
	tick = 0
	pending.clear()
	music_cues.clear()
	ducks.clear()
	music_started = false
	music_origin = -1
	enabled = true
	return true


## Call after the sim stepped (any number of ticks). Reads the new events itself.
func update(sim: RefCounted) -> void:
	if not enabled or sim == null:
		return
	var events: Array = sim.get_events_since(event_cursor)
	event_cursor += events.size()
	tick = sim.get_tick()
	var due: Dictionary = planner.feed_live(events, tick)
	if due.has("music_origin"):
		music_origin = due["music_origin"]
	pending.append_array(due["cues"])
	pending.sort_custom(func(a, b): return a["tick"] < b["tick"])
	if not due["music"].is_empty():
		music_cues.append_array(due["music"])
		music_cues.sort_custom(func(x, y): return x["sample"] < y["sample"])
	ducks.append_array(due["ducks"])
	while not pending.is_empty() and int(pending[0]["tick"]) <= tick:
		_play(pending.pop_front())


func set_paused(paused: bool) -> void:
	for p in sfx:
		p.stream_paused = paused
	for p in music:
		p.stream_paused = paused
	set_process(not paused)


func stop() -> void:
	for p in sfx:
		p.stop()
	for p in music:
		p.stop()
	enabled = false


func _process(_delta: float) -> void:
	if not enabled:
		return
	var now := float(tick) / SimC.TICKS_PER_SECOND
	# Music cues due by now set new ramp targets.
	while not music_cues.is_empty() and float(music_cues[0]["sample"]) / 48000.0 <= now:
		var m: Dictionary = music_cues.pop_front()
		var layer := int(m["layer"])
		var r: Dictionary = ramps[layer]
		r["from"] = _ramp_value(r, now)
		r["to"] = float(m["gain"])
		r["start"] = now
		r["len"] = float(m["fade"]) / 48000.0
		if layer >= 1 and layer <= 3 and not music_started and music_origin >= 0:
			_start_loops()
		elif layer == 0 and not music[0].playing and r["to"] > 0.0:
			music[0].play()
	var bus := _ramp_value(ramps[LAYER_BUS], now)
	var duck_db := 0.0
	for d in ducks:
		var t: float = now - float(d["sample"]) / 48000.0
		var hold: float = float(d["hold"]) / 48000.0
		if t < 0.0 or t > DUCK_IN + hold + DUCK_OUT:
			continue
		var k := t / DUCK_IN if t < DUCK_IN else (1.0 if t < DUCK_IN + hold else 1.0 - (t - DUCK_IN - hold) / DUCK_OUT)
		duck_db = minf(duck_db, float(d["depth_db"]) * k)
	for i in range(LAYERS.size()):
		var g := _ramp_value(ramps[i], now) * bus
		music[i].volume_db = linear_to_db(g) + MUSIC_DB + PREVIEW_DB + duck_db if g > 0.0005 else -80.0


func _start_loops() -> void:
	music_started = true
	for i in range(1, LAYERS.size()):
		if music[i].stream:
			music[i].play()


func _ramp_value(r: Dictionary, now: float) -> float:
	if r["len"] <= 0.0 or now >= r["start"] + r["len"]:
		return r["to"]
	if now <= r["start"]:
		return r["from"]
	return lerpf(r["from"], r["to"], (now - r["start"]) / r["len"])


func _play(cue: Dictionary) -> void:
	var list: Array = _streams.get(cue["group"], [])
	if list.is_empty():
		return
	var p: AudioStreamPlayer = sfx[next_voice]
	next_voice = (next_voice + 1) % sfx.size()
	p.stream = list[int(cue["variant"]) % list.size()]
	p.volume_db = float(cue["gain_db"]) + PREVIEW_DB
	p.pitch_scale = float(cue["rate"])
	p.play()


static func _load_streams() -> void:
	var text := FileAccess.get_file_as_string("res://audio/bank.json")
	var bank: Variant = JSON.parse_string(text)
	if typeof(bank) != TYPE_DICTIONARY:
		return
	var groups: Dictionary = bank["groups"]
	for group in groups:
		var list: Array = []
		for rel in groups[group]:
			var bytes := FileAccess.get_file_as_bytes("res://audio".path_join(rel))
			var s := AudioStreamWAV.load_from_buffer(bytes)
			if s == null:
				continue
			if String(group).begins_with("music_"):
				set_whole_loop(s)
			list.append(s)
		_streams[group] = list


## Loops the whole clip. Godot's WAV mixer plays loop_end itself before wrapping, so it must be
## the last frame, not the frame count: one past the end reads beyond the sample data. Desktop
## allocators hide that; Android's (Scudo) puts a guard page right after big buffers, and the app
## crashed the first time a music layer looped, a few seconds into the match.
static func set_whole_loop(s: AudioStreamWAV) -> void:
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_begin = 0
	s.loop_end = maxi(_frame_count(s) - 1, 0)


## Frames of PCM in a WAV stream (8 or 16 bit, mono or stereo), from the data size.
static func _frame_count(s: AudioStreamWAV) -> int:
	var bytes_per_sample := 1 if s.format == AudioStreamWAV.FORMAT_8_BITS else 2
	return s.data.size() / (bytes_per_sample * (2 if s.stereo else 1))
