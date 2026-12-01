extends Screen
## Assinatura Pro, without dark patterns: total price and charge date in plain text, "Agora não"
## right under the button, close at the top, and a reminder 2 days before the first charge.
## Billing isn't wired yet: the button says so in a toast.

## Prices and trial in one place, so they are easy to change.
const TRIAL_DAYS := 7
const PLANS := {
	"anual": {"name": "Anual", "price": "R$ 99,90", "per": "R$ 8,33 por mês", "charge": "R$ 99,90"},
	"mensal": {"name": "Mensal", "price": "R$ 14,90", "per": "por mês", "charge": "R$ 14,90"},
}
const BENEFITS := [
	["Sem marca d’água", "o vídeo sai limpo"],
	["Exportar em 4K", "e 1080p a 60 qps sem limite"],
	["Todos os modos e arenas", "inclusive os novos de cada mês"],
	["Achar a melhor com 200 partidas", "no grátis são 50"],
]
const MONTHS := ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]

var _plan := "anual"
var _plans_box: HBoxContainer
var _terms: Label


func build() -> void:
	set_top("Assinatura", "close")
	body.add_child(UI.title("Rebuliço Pro", 30))
	body.add_child(UI.label("Para quem posta toda semana. O grátis continua fazendo vídeos completos em 1080p.", 15, 700, RB.LILAS))
	var list := UI.vbox(12)
	for b in BENEFITS:
		var h := UI.hbox(12)
		var dot := PanelContainer.new()
		var sb := RB.flat(RB.FOLHA, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2.5))
		dot.add_theme_stylebox_override("panel", sb)
		dot.custom_minimum_size = Vector2(RB.px(30), RB.px(30))
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.add_child(UI.icon("check", 16))
		h.add_child(dot)
		var tv := UI.vbox(0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(UI.label(b[0], 15, 900))
		tv.add_child(UI.label(b[1], 13, 700, RB.LILAS))
		h.add_child(tv)
		list.add_child(h)
	body.add_child(list)
	_plans_box = UI.hbox(12)
	body.add_child(_plans_box)
	_terms = UI.label("", 13, 700, RB.INK)
	body.add_child(_terms)
	_refresh()

	set_bottom([UI.primary("Começar %d dias grátis" % TRIAL_DAYS, func(): toast("A loja ainda não está ligada nesta versão."))])
	var row := UI.hbox(8)
	var later := UI.button("Agora não", "Ghost", "", 44)
	later.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	later.pressed.connect(func(): Nav.back())
	row.add_child(later)
	var restore := UI.button("Restaurar compra", "Ghost", "", 44)
	restore.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	restore.pressed.connect(func(): toast("Nenhuma compra encontrada nesta conta."))
	row.add_child(restore)
	(bottom.get_child(0).get_child(0) as VBoxContainer).add_child(row)


func _refresh() -> void:
	for c in _plans_box.get_children():
		c.queue_free()
	for id in ["anual", "mensal"]:
		var p: Dictionary = PLANS[id]
		var on: bool = id == _plan
		var v := UI.vbox(2)
		var top := UI.hbox(6)
		var n := UI.label(p["name"], 15, 900)
		n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(n)
		var radio := PanelContainer.new()
		var sb := RB.flat(RB.INK if on else RB.BRANCO, 999)
		sb.border_color = RB.INK
		sb.set_border_width_all(RB.pxi(2.5))
		radio.add_theme_stylebox_override("panel", sb)
		radio.custom_minimum_size = Vector2(RB.px(26), RB.px(26))
		if on:
			radio.add_child(UI.icon("check", 14, RB.BRANCO))
		top.add_child(radio)
		v.add_child(top)
		v.add_child(UI.title(p["price"], 24))
		v.add_child(UI.label(p["per"], 13, 800, RB.LILAS))
		var card := UI.tap_card(v, RB.GEMA_CLARA if on else RB.BRANCO, _pick.bind(id),
			"Plano %s, %s %s%s" % [p["name"], p["price"], p["per"], " (escolhido)" if on else ""], 18, 4, 14)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_plans_box.add_child(card)
	var p2: Dictionary = PLANS[_plan]
	_terms.text = "%d dias grátis. Nada é cobrado hoje; a primeira cobrança, de %s, é em %s. Avisamos 2 dias antes. Cancele quando quiser na loja." % [
		TRIAL_DAYS, p2["charge"], _charge_date()]


func _pick(id: String) -> void:
	_plan = id
	_refresh()


static func _charge_date() -> String:
	var d := Time.get_date_dict_from_unix_time(int(Time.get_unix_time_from_system()) + TRIAL_DAYS * 86400)
	return "%d de %s" % [d["day"], MONTHS[int(d["month"]) - 1]]
