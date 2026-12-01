class_name BuiltinContent
extends RefCounted
## The app's presets for each game mode, in the shape the UI uses (see Repo). The cast and the
## arenas are content documents now (res://content, res://data/content); what an arena needs for a
## mode comes from the engine's mode document, "needs" here is only the fallback.

## Each mode lists its five tunable parameters.
const MODES := [
	{"id": "race", "name": "Corrida Maluca", "kind": "race", "tagline": "O primeiro a cruzar a linha vence.",
		"duration": "~45 s", "icon": "flag", "needs": ["finish"],
		"params": [
			{"key": "podium", "label": "Vencedores no pódio", "type": "stepper", "min": 1, "max": 5, "default": 3},
			{"key": "max_seconds", "label": "Tempo limite", "type": "segment", "options": [30, 45, 60, 90], "suffix": " s", "default": 60},
			{"key": "obstacles", "label": "Obstáculos", "type": "segment", "options": ["poucos", "normal", "muitos"], "labels": ["Poucos", "Normal", "Muitos"], "default": "normal"},
			{"key": "start", "label": "Largada", "type": "segment", "options": ["juntos", "fila"], "labels": ["Todos juntos", "Em fila"], "default": "juntos"},
			{"key": "chaos_boost", "label": "Caos extra", "desc": "Todo mundo fica mais imprevisível", "type": "toggle", "default": false},
		]},
	{"id": "last_standing", "name": "Último de Pé", "kind": "last_standing", "tagline": "A plataforma encolhe; quem cai, sai.",
		"duration": "~60 s", "icon": "trophy", "needs": ["platform"],
		"params": [
			{"key": "podium", "label": "Vencedores no pódio", "type": "stepper", "min": 1, "max": 5, "default": 3},
			{"key": "max_seconds", "label": "Tempo limite", "type": "segment", "options": [45, 60, 90, 120], "suffix": " s", "default": 60},
			{"key": "shrink_start", "label": "Começa a encolher", "type": "segment", "options": [6, 12, 20], "suffix": " s", "default": 12},
			{"key": "platform", "label": "Tamanho do ringue", "type": "segment", "options": ["pequeno", "medio", "grande"], "labels": ["Pequeno", "Médio", "Grande"], "default": "medio"},
			{"key": "chaos_boost", "label": "Caos extra", "desc": "Todo mundo fica mais imprevisível", "type": "toggle", "default": false},
		]},
	{"id": "red_light", "name": "Sinal Vermelho/Verde", "kind": "red_light", "tagline": "Mexeu no vermelho, congela.",
		"duration": "~50 s", "icon": "alert", "needs": ["finish"],
		"params": [
			{"key": "podium", "label": "Vencedores no pódio", "type": "stepper", "min": 1, "max": 5, "default": 3},
			{"key": "max_seconds", "label": "Tempo limite", "type": "segment", "options": [45, 60, 90, 120], "suffix": " s", "default": 90},
			{"key": "red_length", "label": "Sinal vermelho", "type": "segment", "options": ["curto", "normal", "longo"], "labels": ["Curto", "Normal", "Longo"], "default": "normal"},
			{"key": "tolerance", "label": "Fiscal", "type": "segment", "options": ["bonzinho", "normal", "rigoroso"], "labels": ["Bonzinho", "Normal", "Rigoroso"], "default": "normal"},
			{"key": "chaos_boost", "label": "Caos extra", "desc": "Todo mundo fica mais imprevisível", "type": "toggle", "default": false},
		]},
]

const NEED_REASON := {
	"finish": "não tem linha de chegada",
	"platform": "não tem plataforma que encolhe",
}

## Matches that ship in "Seus vídeos" before the player made any.
const SAMPLE_VIDEOS := []
