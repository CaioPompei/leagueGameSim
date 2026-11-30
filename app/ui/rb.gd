class_name RB
extends RefCounted
## Rebuliço design tokens and the app Theme. Sizes in this file and in the UI kit are written in
## mockup pixels (the caderno draws phones 390 px wide) and multiplied by S, so a 56 px button in
## the caderno is a 56 * S px button on the 1080 px wide viewport.

const S := 1080.0 / 390.0

# Colours (caderno "Kit de componentes" > Tokens)
const ALGODAO := Color("#FFF7EE")   # background
const BRANCO := Color("#FFFFFF")    # cards
const INK := Color("#241133")       # Berinjela: text, outlines, hard shadows
const TOMATE := Color("#FF4B3E")    # primary, Studio
const TOMATE_ESC := Color("#C8241A")  # text links
const GEMA := Color("#FFC531")      # rules, play
const GEMA_CLARA := Color("#FFE08A")  # selected
const LILAS := Color("#6B5C7B")     # secondary text
const FOLHA := Color("#2EC27E")     # done, on
const ERRO := Color("#E5243B")
const CEU := Color("#3FA9F5")       # Simulação
const CEU_CLARO := Color("#D6ECFC")
const MENTA := Color("#BDF2D5")
const AREIA := Color("#F1E4D2")     # segmented track, sand panels
const LINHA := Color("#E9DCCB")
const OFF := Color("#C9BFD3")
const LARANJA := Color("#FF8A1F")
const ERRO_CLARO := Color("#FFD0D3")

## The twelve swatches of the competitor editor, with names for screen readers.
const SWATCHES := [
	["#FF4B3E", "Tomate"], ["#FFC531", "Gema"], ["#3FA9F5", "Céu"], ["#2EC27E", "Folha"],
	["#FF7AC6", "Chiclete"], ["#8C5CFF", "Uva"], ["#FF8A1F", "Laranja"], ["#19C3C3", "Piscina"],
	["#B8E04A", "Limão"], ["#F2EFEA", "Nuvem"], ["#7A4E3A", "Chocolate"], ["#3B3550", "Noite"],
]

static var _display: Font
static var _text: Dictionary = {}


static func px(v: float) -> float:
	return v * S


static func pxi(v: float) -> int:
	return int(round(v * S))


## Lilita One: titles and big numbers.
static func display_font() -> Font:
	if _display == null:
		_display = load("res://ui/fonts/LilitaOne-Regular.ttf")
	return _display


## Nunito at a given weight (600-900); the file is a variable font.
static func text_font(weight := 700) -> Font:
	if not _text.has(weight):
		var fv := FontVariation.new()
		fv.base_font = load("res://ui/fonts/Nunito-Variable.ttf")
		fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_text[weight] = fv
	return _text[weight]


## Card / button box: white fill, Berinjela outline, and a thicker bottom border that stands in
## for the caderno's hard "0 4px 0" shadow.
static func box(bg: Color, radius := 18.0, border := 3.0, shadow := 4.0, border_color := INK) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border_color
	sb.set_border_width_all(pxi(border))
	sb.border_width_bottom = pxi(border + shadow)
	sb.set_corner_radius_all(pxi(radius))
	sb.corner_detail = 10
	sb.anti_aliasing = true
	return sb


static func flat(bg: Color, radius := 0.0) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(pxi(radius))
	sb.corner_detail = 10
	return sb


static func with_margins(sb: StyleBox, h: float, v: float) -> StyleBox:
	sb.content_margin_left = px(h)
	sb.content_margin_right = px(h)
	sb.content_margin_top = px(v)
	sb.content_margin_bottom = px(v)
	return sb


static var _theme: Theme

static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = text_font(800)
	t.default_font_size = pxi(15)
	t.set_color("font_color", "Label", INK)

	# Buttons: Secondary by default (white, outlined). Variations below.
	_button_styles(t, "Button", BRANCO, INK, 999.0, 2.5, 4.0)
	t.set_font_size("font_size", "Button", pxi(17))

	t.set_type_variation("Primary", "Button")
	_button_styles(t, "Primary", TOMATE, INK, 999.0, 3.0, 4.0)
	t.set_font_size("font_size", "Primary", pxi(18))

	t.set_type_variation("Chip", "Button")
	_button_styles(t, "Chip", BRANCO, INK, 999.0, 2.0, 0.0, 14.0, 8.0)
	t.set_stylebox("pressed", "Chip", with_margins(box(GEMA_CLARA, 999.0, 2.0, 0.0), 14, 8))
	t.set_stylebox("hover_pressed", "Chip", with_margins(box(GEMA_CLARA, 999.0, 2.0, 0.0), 14, 8))
	t.set_font_size("font_size", "Chip", pxi(14))

	t.set_type_variation("TextLink", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		t.set_stylebox(st, "TextLink", with_margins(StyleBoxEmpty.new(), 6, 8) if st != "focus" else StyleBoxEmpty.new())
	t.set_color("font_color", "TextLink", TOMATE_ESC)
	t.set_color("font_hover_color", "TextLink", TOMATE_ESC)
	t.set_color("font_pressed_color", "TextLink", INK)
	t.set_color("font_focus_color", "TextLink", TOMATE_ESC)
	t.set_font_size("font_size", "TextLink", pxi(15))

	t.set_type_variation("Ghost", "Button")
	for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		t.set_stylebox(st, "Ghost", with_margins(StyleBoxEmpty.new(), 8, 8))
	t.set_stylebox("focus", "Ghost", StyleBoxEmpty.new())
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, "Ghost", INK)
	t.set_color("font_disabled_color", "Ghost", LILAS)

	# Panels
	t.set_stylebox("panel", "PanelContainer", with_margins(box(BRANCO, 18.0, 3.0, 4.0), 14, 14))
	t.set_type_variation("CardSelected", "PanelContainer")
	t.set_stylebox("panel", "CardSelected", with_margins(box(GEMA_CLARA, 18.0, 3.0, 4.0), 14, 14))
	t.set_type_variation("Sand", "PanelContainer")
	t.set_stylebox("panel", "Sand", with_margins(flat(AREIA, 16.0), 14, 12))
	t.set_type_variation("Bare", "PanelContainer")
	t.set_stylebox("panel", "Bare", StyleBoxEmpty.new())

	# Fields
	var field := box(BRANCO, 14.0, 2.5, 0.0)
	with_margins(field, 14, 12)
	t.set_stylebox("normal", "LineEdit", field)
	var focus := box(BRANCO, 14.0, 3.0, 0.0, TOMATE)
	with_margins(focus, 14, 12)
	t.set_stylebox("focus", "LineEdit", focus)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("caret_color", "LineEdit", TOMATE)
	t.set_color("selection_color", "LineEdit", GEMA_CLARA)
	t.set_color("font_placeholder_color", "LineEdit", LILAS)
	t.set_font_size("font_size", "LineEdit", pxi(16))

	# Slider: yellow fill, sand track, white knob with outline
	var track := flat(AREIA, 999.0)
	track.border_color = INK
	track.set_border_width_all(pxi(2))
	track.content_margin_top = px(6)
	track.content_margin_bottom = px(6)
	t.set_stylebox("slider", "HSlider", track)
	var fill := flat(GEMA, 999.0)
	fill.border_color = INK
	fill.set_border_width_all(pxi(2))
	fill.content_margin_top = px(6)
	fill.content_margin_bottom = px(6)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var knob := _knob_texture()
	t.set_icon("grabber", "HSlider", knob)
	t.set_icon("grabber_highlight", "HSlider", knob)
	t.set_icon("grabber_disabled", "HSlider", knob)
	t.set_constant("center_grabber", "HSlider", 1)

	# Scroll bars stay thin and quiet
	var sbar := flat(Color(INK, 0.25), 999.0)
	sbar.content_margin_left = px(2)
	sbar.content_margin_right = px(2)
	t.set_stylebox("grabber", "VScrollBar", sbar)
	t.set_stylebox("grabber_highlight", "VScrollBar", sbar)
	t.set_stylebox("grabber_pressed", "VScrollBar", sbar)
	t.set_stylebox("scroll", "VScrollBar", StyleBoxEmpty.new())
	t.set_stylebox("grabber", "HScrollBar", sbar)
	t.set_stylebox("grabber_highlight", "HScrollBar", sbar)
	t.set_stylebox("grabber_pressed", "HScrollBar", sbar)
	t.set_stylebox("scroll", "HScrollBar", StyleBoxEmpty.new())

	t.set_stylebox("panel", "TooltipPanel", with_margins(flat(INK, 10), 10, 6))
	t.set_color("font_color", "TooltipLabel", ALGODAO)
	_theme = t
	return t


static func _button_styles(t: Theme, type: String, bg: Color, fg: Color, radius: float, border: float,
		shadow: float, mh := 18.0, mv := 0.0) -> void:
	var normal := with_margins(box(bg, radius, border, shadow), mh, mv)
	var hover := with_margins(box(bg.lightened(0.06), radius, border, shadow), mh, mv)
	# Pressed: the shadow collapses and the label sinks by the same amount.
	var pressed := with_margins(box(bg.darkened(0.06), radius, border, 0.0), mh, mv)
	pressed.content_margin_top = px(mv + shadow)
	var disabled := with_margins(box(Color("#EDE3F0"), radius, border, 0.0, OFF), mh, mv)
	t.set_stylebox("normal", type, normal)
	t.set_stylebox("hover", type, hover)
	t.set_stylebox("pressed", type, pressed)
	t.set_stylebox("hover_pressed", type, pressed)
	t.set_stylebox("disabled", type, disabled)
	var focus := box(Color.TRANSPARENT, radius, 0.0, 0.0)
	focus.draw_center = false
	focus.border_color = CEU
	focus.set_border_width_all(pxi(3))
	focus.expand_margin_left = px(3)
	focus.expand_margin_right = px(3)
	focus.expand_margin_top = px(3)
	focus.expand_margin_bottom = px(3)
	t.set_stylebox("focus", type, focus)
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(c, type, fg)
	t.set_color("font_disabled_color", type, LILAS)
	t.set_color("icon_normal_color", type, fg)
	t.set_color("icon_hover_color", type, fg)
	t.set_color("icon_pressed_color", type, fg)
	t.set_color("icon_focus_color", type, fg)
	t.set_color("icon_hover_pressed_color", type, fg)
	t.set_color("icon_disabled_color", type, LILAS)
	t.set_constant("h_separation", type, pxi(8))
	t.set_constant("icon_max_width", type, pxi(22))


static func _knob_texture() -> Texture2D:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="26" height="26" viewBox="0 0 26 26"><circle cx="13" cy="13" r="11" fill="#FFFFFF" stroke="#241133" stroke-width="2.5"/></svg>'
	var img := Image.new()
	img.load_svg_from_string(svg, S)
	return ImageTexture.create_from_image(img)
