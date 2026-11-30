class_name Icons
extends RefCounted
## Stroke icons from the caderno (24x24 viewBox, round caps), rasterised from SVG on demand and
## cached per name, size and colour.

const PATHS := {
	"back": "M15 18l-6-6 6-6",
	"close": "M6 6l12 12M18 6L6 18",
	"plus": "M12 5v14M5 12h14",
	"minus": "M5 12h14",
	"shuffle": "M16 3h5v5M4 20L21 3M21 16v5h-5M15 15l6 6M4 4l5 5",
	"check": "M5 12l5 5L20 7",
	"undo": "M9 14L4 9l5-5M4 9h11a5 5 0 010 10h-3",
	"redo": "M15 14l5-5-5-5M20 9H9a5 5 0 000 10h3",
	"pause": "M8 5v14M16 5v14",
	"rew": "M11 17l-5-5 5-5M18 17l-5-5 5-5",
	"fwd": "M13 17l5-5-5-5M6 17l5-5-5-5",
	"rotl": "M3 12a9 9 0 109-9 9 9 0 00-6.4 2.6L3 8M3 3v5h5",
	"rotr": "M21 12a9 9 0 11-9-9 9 9 0 016.4 2.6L21 8M21 3v5h-5",
	"trash": "M4 7h16M10 11v6M14 11v6M5 7l1 13h12l1-13M9 7V4h6v3",
	"copy": "M9 9h11v11H9zM5 15H4V4h11v1",
	"share": "M12 3v13M7 8l5-5 5 5M5 14v6h14v-6",
	"download": "M12 3v13M7 11l5 5 5-5M5 21h14",
	"gear": "M12 15a3 3 0 100-6 3 3 0 000 6zM19 12l2-1-1-3-2 .3-1.3-1.3L17 5l-3-1-1 2h-2l-1-2-3 1 .3 2L6 8.3 4 8l-1 3 2 1v0l-2 1 1 3 2-.3 1.3 1.3L7 19l3 1 1-2h2l1 2 3-1-.3-2 1.3-1.3 2 .3 1-3z",
	"search": "M11 18a7 7 0 100-14 7 7 0 000 14zM21 21l-5-5",
	"lock": "M6 11h12v10H6zM8 11V7a4 4 0 018 0v4",
	"image": "M3 5h18v14H3zM3 16l5-5 4 4 3-3 6 6",
	"camera": "M4 8h3l2-3h6l2 3h3v11H4zM12 17a4 4 0 100-8 4 4 0 000 8z",
	"sparkle": "M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z",
	"home": "M4 11l8-7 8 7v9h-5v-6H9v6H4z",
	"grid": "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
	"flag": "M5 21V4M5 4h11l-2 4 2 4H5",
	"film": "M4 5h16v14H4zM10 9l5 3-5 3z",
	"music": "M9 18V5l11-2v13M9 18a3 3 0 11-6 0 3 3 0 016 0zM20 16a3 3 0 11-6 0 3 3 0 016 0z",
	"chev": "M9 6l6 6-6 6",
	"chevd": "M6 9l6 6 6-6",
	"more": "M5 12h.01M12 12h.01M19 12h.01",
	"users": "M9 11a4 4 0 100-8 4 4 0 000 8zM2 21v-1a6 6 0 0112 0v1M16 3.5a4 4 0 010 7.5M22 21v-1a6 6 0 00-4-5.6",
	"map": "M3 6l6-3 6 3 6-3v15l-6 3-6-3-6 3zM9 3v15M15 6v15",
	"clock": "M12 21a9 9 0 100-18 9 9 0 000 18zM12 7v5l3 2",
	"eye": "M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12zM12 15a3 3 0 100-6 3 3 0 000 6z",
	"bolt": "M13 2L4 14h7l-1 8 9-12h-7z",
	"alert": "M12 3l10 18H2zM12 10v5M12 18h.01",
	"folder": "M3 6h6l2 2h10v11H3z",
	"info": "M12 21a9 9 0 100-18 9 9 0 000 18zM12 11v6M12 7h.01",
	"globe": "M12 21a9 9 0 100-18 9 9 0 000 18zM3 12h18M12 3a14 14 0 010 18M12 3a14 14 0 000 18",
	"volume": "M4 9h4l5-4v14l-5-4H4zM17 9a4 4 0 010 6",
	"move": "M12 3v18M3 12h18M8 7l4-4 4 4M8 17l4 4 4-4M7 8l-4 4 4 4M17 8l4 4-4 4",
	"db": "M4 6c0-1.7 3.6-3 8-3s8 1.3 8 3v12c0 1.7-3.6 3-8 3s-8-1.3-8-3zM4 6c0 1.7 3.6 3 8 3s8-1.3 8-3M4 12c0 1.7 3.6 3 8 3s8-1.3 8-3",
	"star": "M12 3l2.7 5.6 6.1.9-4.4 4.3 1 6.1L12 17l-5.4 2.9 1-6.1L3.2 9.5l6.1-.9z",
	"wand": "M4 20L15 9M14 4v3M20 10h-3M18 6l-2 2",
	"phone": "M7 2h10v20H7zM11 18h2",
	"trophy": "M8 4h8v5a4 4 0 01-8 0zM8 6H4a3 3 0 003 4M16 6h4a3 3 0 01-3 4M12 13v4M8 21h8M9 17h6",
	"link": "M10 14a4 4 0 006 0l3-3a4 4 0 00-6-6l-1 1M14 10a4 4 0 00-6 0l-3 3a4 4 0 006 6l1-1",
	"scissors": "M6 9a3 3 0 100-6 3 3 0 000 6zM6 21a3 3 0 100-6 3 3 0 000 6zM8.5 7.5L20 19M8.5 16.5L20 5",
}

static var _cache: Dictionary = {}


## size is in mockup px; the texture is rasterised at the real (x S) size so it stays sharp.
static func get_icon(name: String, size := 22.0, color := RB.INK, stroke := 2.4) -> Texture2D:
	var key := "%s|%s|%s|%s" % [name, size, color.to_html(false), stroke]
	if _cache.has(key):
		return _cache[key]
	var hex := "#" + color.to_html(false)
	var body := ""
	if name == "play":
		body = '<path d="M7 4l13 8-13 8z" fill="%s"/>' % hex
	elif name == "dot":
		body = '<circle cx="12" cy="12" r="6" fill="%s"/>' % hex
	else:
		var w := 3.4 if name == "more" else stroke
		body = '<path d="%s" fill="none" stroke="%s" stroke-width="%s" stroke-linecap="round" stroke-linejoin="round"/>' % [PATHS.get(name, PATHS["info"]), hex, w]
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">%s</svg>' % body
	var img := Image.new()
	img.load_svg_from_string(svg, size / 24.0 * RB.S)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex
