class_name BuiltinContent
extends RefCounted
## Content that ships with the app, in the shape the UI uses (see ContentRepo for the schema).
## Temporary: the engine front is moving content to JSON files behind a GDExtension API. When it
## lands, ContentRepo reads from there and this file goes away.

const COMPETITORS := [
	{"id": "ze-quina", "name": "Zé Quina", "shape": "quadrado", "color": "#FF4B3E", "uses": 5,
		"attrs": {"speed": 0.72, "weight": 0.35, "size": 0.5, "bounce": 0.8},
		"personality": {"aggression": 0.7, "caution": 0.25, "greed": 0.55, "reaction": 0.8, "chaos": 0.4}},
	{"id": "dona-gota", "name": "Dona Gota", "shape": "circulo", "color": "#FFC531", "uses": 7,
		"attrs": {"speed": 0.55, "weight": 0.5, "size": 0.5, "bounce": 0.5},
		"personality": {"aggression": 0.35, "caution": 0.7, "greed": 0.4, "reaction": 0.6, "chaos": 0.2}},
	{"id": "trapezio", "name": "Trapézio", "shape": "triangulo", "color": "#3FA9F5", "uses": 2,
		"attrs": {"speed": 0.6, "weight": 0.45, "size": 0.45, "bounce": 0.3},
		"personality": {"aggression": 0.5, "caution": 0.5, "greed": 0.6, "reaction": 0.5, "chaos": 0.5}},
	{"id": "biscoito", "name": "Biscoito", "shape": "hexagono", "color": "#2EC27E", "uses": 0,
		"attrs": {"speed": 0.5, "weight": 0.6, "size": 0.55, "bounce": 0.35},
		"personality": {"aggression": 0.3, "caution": 0.6, "greed": 0.3, "reaction": 0.7, "chaos": 0.3}},
	{"id": "pacoca", "name": "Paçoca", "shape": "capsula", "color": "#FF7AC6", "uses": 3,
		"attrs": {"speed": 0.58, "weight": 0.5, "size": 0.5, "bounce": 0.6},
		"personality": {"aggression": 0.55, "caution": 0.4, "greed": 0.5, "reaction": 0.55, "chaos": 0.65}},
	{"id": "tijolinho", "name": "Tijolinho", "shape": "quadrado", "color": "#8C5CFF", "uses": 1,
		"attrs": {"speed": 0.4, "weight": 0.85, "size": 0.6, "bounce": 0.2},
		"personality": {"aggression": 0.65, "caution": 0.55, "greed": 0.35, "reaction": 0.75, "chaos": 0.35}},
	{"id": "marimba", "name": "Marimba", "shape": "circulo", "color": "#FF8A1F", "uses": 0,
		"attrs": {"speed": 0.75, "weight": 0.3, "size": 0.45, "bounce": 0.55},
		"personality": {"aggression": 0.75, "caution": 0.2, "greed": 0.6, "reaction": 0.45, "chaos": 0.55}},
	{"id": "pipoca", "name": "Pipoca", "shape": "triangulo", "color": "#19C3C3", "uses": 0,
		"attrs": {"speed": 0.65, "weight": 0.35, "size": 0.4, "bounce": 0.75},
		"personality": {"aggression": 0.5, "caution": 0.35, "greed": 0.45, "reaction": 0.6, "chaos": 0.5}},
	{"id": "jabuti", "name": "Jabuti", "shape": "hexagono", "color": "#B8E04A", "uses": 0,
		"attrs": {"speed": 0.3, "weight": 0.9, "size": 0.6, "bounce": 0.15},
		"personality": {"aggression": 0.2, "caution": 0.8, "greed": 0.2, "reaction": 0.5, "chaos": 0.15}},
	{"id": "faisca", "name": "Faísca", "shape": "triangulo", "color": "#FF4B3E", "uses": 0,
		"attrs": {"speed": 0.9, "weight": 0.25, "size": 0.4, "bounce": 0.5},
		"personality": {"aggression": 0.85, "caution": 0.15, "greed": 0.7, "reaction": 0.85, "chaos": 0.6}},
	{"id": "nuvem", "name": "Nuvem", "shape": "capsula", "color": "#F2EFEA", "uses": 0,
		"attrs": {"speed": 0.45, "weight": 0.2, "size": 0.55, "bounce": 0.9},
		"personality": {"aggression": 0.15, "caution": 0.5, "greed": 0.3, "reaction": 0.4, "chaos": 0.8}},
	{"id": "caramelo", "name": "Caramelo", "shape": "circulo", "color": "#7A4E3A", "uses": 0,
		"attrs": {"speed": 0.55, "weight": 0.65, "size": 0.5, "bounce": 0.4},
		"personality": {"aggression": 0.6, "caution": 0.45, "greed": 0.5, "reaction": 0.5, "chaos": 0.3}},
]

## Each mode lists what an arena needs to host it ("needs") and its five tunable parameters.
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
		"duration": "~50 s", "icon": "alert", "needs": ["finish", "open"],
		"params": [
			{"key": "podium", "label": "Vencedores no pódio", "type": "stepper", "min": 1, "max": 5, "default": 3},
			{"key": "max_seconds", "label": "Tempo limite", "type": "segment", "options": [45, 60, 90, 120], "suffix": " s", "default": 90},
			{"key": "red_length", "label": "Sinal vermelho", "type": "segment", "options": ["curto", "normal", "longo"], "labels": ["Curto", "Normal", "Longo"], "default": "normal"},
			{"key": "tolerance", "label": "Fiscal", "type": "segment", "options": ["bonzinho", "normal", "rigoroso"], "labels": ["Bonzinho", "Normal", "Rigoroso"], "default": "normal"},
			{"key": "chaos_boost", "label": "Caos extra", "desc": "Todo mundo fica mais imprevisível", "type": "toggle", "default": false},
		]},
]

## Arenas say which features they have; ContentRepo.arena_fit() turns that into the modes they host.
## "finish": has start and finish lines; "platform": a round platform that can shrink;
## "open": the track is free of moving hazards (Sinal needs everyone to be able to stop).
const ARENAS := [
	{"id": "pista-confete", "name": "Pista Confete", "floor": "#BDF2D5", "features": ["finish"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": [
			{"kind": "bumper", "x": 2.2, "y": 11.0, "radius": 0.45}, {"kind": "bumper", "x": 6.8, "y": 11.0, "radius": 0.45},
			{"kind": "bumper", "x": 4.5, "y": 8.6, "radius": 0.45}, {"kind": "bumper", "x": 1.8, "y": 6.0, "radius": 0.45},
			{"kind": "bumper", "x": 7.2, "y": 6.0, "radius": 0.45},
			{"kind": "spinner", "x": 4.5, "y": 4.0, "w": 2.6, "h": 0.25, "spin": 2.2}]},
		"lines": {"start_y": 14.5, "finish_y": 1.5}},
	{"id": "rua-do-semaforo", "name": "Rua do Semáforo", "floor": "#FFD9C2", "features": ["finish", "open"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": [
			{"kind": "wall", "x": 2.0, "y": 9.0, "w": 2.2, "h": 0.3}, {"kind": "wall", "x": 7.0, "y": 6.5, "w": 2.2, "h": 0.3}]},
		"lines": {"start_y": 14.0, "finish_y": 3.0}},
	{"id": "ladeira-do-quique", "name": "Ladeira do Quique", "floor": "#FFE7D1", "features": ["finish"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": [
			{"kind": "bumper", "x": 1.6, "y": 12.0, "radius": 0.5}, {"kind": "bumper", "x": 4.5, "y": 12.0, "radius": 0.5},
			{"kind": "bumper", "x": 7.4, "y": 12.0, "radius": 0.5}, {"kind": "bumper", "x": 3.0, "y": 9.5, "radius": 0.5},
			{"kind": "bumper", "x": 6.0, "y": 9.5, "radius": 0.5}, {"kind": "bumper", "x": 1.6, "y": 7.0, "radius": 0.5},
			{"kind": "bumper", "x": 4.5, "y": 7.0, "radius": 0.5}, {"kind": "bumper", "x": 7.4, "y": 7.0, "radius": 0.5},
			{"kind": "bumper", "x": 3.0, "y": 4.5, "radius": 0.5}, {"kind": "bumper", "x": 6.0, "y": 4.5, "radius": 0.5}]},
		"lines": {"start_y": 14.5, "finish_y": 1.8}},
	{"id": "corredor-largo", "name": "Corredor Largo", "floor": "#D6ECFC", "features": ["finish", "open"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": true, "obstacles": []},
		"lines": {"start_y": 14.0, "finish_y": 3.0}},
	{"id": "ringue-encolhe", "name": "Ringue Encolhe", "floor": "#3B3550", "features": ["platform"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": false, "obstacles": [
			{"kind": "spinner", "x": 4.5, "y": 8.0, "w": 3.4, "h": 0.3, "spin": 1.6, "bounce": 0.6}]},
		"lines": {}, "bounce": 0.6},
	{"id": "ilha-do-piao", "name": "Ilha do Pião", "floor": "#241133", "features": ["platform"],
		"arena": {"width": 9.0, "height": 16.0, "view": "top", "walls": false, "obstacles": [
			{"kind": "bumper", "x": 4.5, "y": 8.0, "radius": 0.6, "bounce": 0.9}]},
		"lines": {}, "bounce": 0.7},
]

const NEED_REASON := {
	"finish": "não tem linha de chegada",
	"platform": "não tem plataforma que encolhe",
	"open": "tem obstáculos que se mexem",
}

## Matches that ship in "Seus vídeos" before the player made any.
const SAMPLE_VIDEOS := []
