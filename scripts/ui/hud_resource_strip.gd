extends HBoxContainer
## Компактная панель ресурсов в верхнем HUD: еда (окорок), золото (монета),
## колонисты (человечек). Иконки рисуются кодом; при наведении tooltip показывает
## запас и прирост за последние ~60 с (rolling-дельта по складу/числу колонистов;
## без выдуманных чисел: если изменений нет — 0.0/мин).

const ResIcon = preload("res://scripts/ui/hud_resource_icon.gd")

var session: GameSession = null
var data: GameData = null
var _chips: Dictionary = {}  # id -> {"ctrl": Control, "value": float, "text": String}
var _samples: Array[Dictionary] = []
var _last_sample_ms: int = 0
var _last_sig: String = ""


class Chip:
	extends Control
	var rid: String = "food"
	var title: String = "Еда"
	var value_text: String = "0"
	var icon_size: float = 21.0
	var hovered: bool = false

	func setup(p_rid: String, p_title: String) -> void:
		rid = p_rid
		title = p_title
		custom_minimum_size = Vector2(54, 30)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_HELP
		# Обновляем только при реальном изменении текста/тултипа.
		mouse_entered.connect(func() -> void:
			hovered = true
			queue_redraw())
		mouse_exited.connect(func() -> void:
			hovered = false
			queue_redraw())
		resized.connect(queue_redraw)

	func _draw() -> void:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color("#1a1510") if hovered else Color(0.063, 0.051, 0.039, 0.94)
		sb.border_color = Color("#c8a35a") if hovered else Color(1, 1, 1, 0.08)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(9)
		draw_style_box(sb, Rect2(Vector2.ZERO, size))
		ResIcon.draw_icon(self, rid, Vector2(17.0, size.y * 0.5), icon_size)
		var font: Font = get_theme_font("font", "Label")
		if font == null:
			font = ThemeDB.fallback_font
		draw_string(font, Vector2(31.0, size.y * 0.5 + 4.6), value_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 34.0, 12, Color("#ece2cb"))


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	add_theme_constant_override("separation", 4)
	alignment = BoxContainer.ALIGNMENT_BEGIN
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_chip("food", "Еда")
	add_chip("gold", "Золото")
	add_chip("colonists", "Колонисты")
	custom_minimum_size = Vector2(0, 30)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	refresh()


func add_chip(id: String, title: String) -> void:
	var c: Chip = Chip.new()
	c.setup(id, title)
	add_child(c)
	_chips[id] = {"ctrl": c, "value": 0.0, "text": "0"}


func _stock_gold(colony: Colony) -> float:
	if colony == null:
		return 0.0
	for key: String in ["gold", "coins", "coin", "gold_ore"]:
		if colony.stock.has(key):
			return colony.stock_of(key)
	return 0.0


func _colonists_count(world: WorldState, sector_id: int, player_id: int) -> int:
	var n: int = 0
	for u: Unit in world.units_in_sector(sector_id, player_id):
		if u != null and u.is_colonist() and not u.is_dead():
			n += 1
	return n


func _fmt_rate(v: float) -> String:
	var sign_text: String = "+" if v >= 0.0 else "−"
	return "%s%.1f/мин" % [sign_text, absf(v)]


func refresh() -> void:
	if session == null or data == null:
		return
	var world: WorldState = session.world
	var colony: Colony = world.colony_in_sector(session.world.planet.capital_sector_id)
	# Для HUD показываем склад текущей сектора-колонии игрока (столица).
	if colony == null:
		for c: Colony in world.colonies.values():
			if c.owner == 1:
				colony = c
				break
	var vals: Dictionary = {
		"food": colony.stock_of("food") if colony != null else 0.0,
		"gold": _stock_gold(colony),
		"colonists": float(_colonists_count(world, session.world.planet.capital_sector_id, 1)),
	}
	var now: int = Time.get_ticks_msec()
	if _samples.is_empty() or now - _last_sample_ms >= 1000:
		_last_sample_ms = now
		var smp: Dictionary = {"t": now}
		for k: String in vals.keys():
			smp[k] = float(vals[k])
		_samples.append(smp)
		while _samples.size() > 2 and now - int(_samples[0]["t"]) > 60000:
			_samples.remove_at(0)
	var rates: Dictionary = {}
	for k: String in vals.keys():
		var r: float = 0.0
		if _samples.size() >= 2:
			var oldest: Dictionary = _samples[0]
			var dt_min: float = float(now - int(oldest["t"])) / 60000.0
			if dt_min >= 0.008:  # не меньше ~0.5 с наблюдения
				r = (float(vals[k]) - float(oldest.get(k, vals[k]))) / dt_min
		rates[k] = r
	var titles: Dictionary = {"food": "Еда", "gold": "Золото", "colonists": "Колонисты"}
	var sig: String = ""
	for k: String in vals.keys():
		var v: float = float(vals[k])
		var txt: String = ("%.0f" % v) if absf(v - roundf(v)) < 0.05 else ("%.1f" % v)
		if k == "colonists":
			txt = str(roundi(v))
		var tip: String = ""
		if k == "colonists":
			tip = "Колонисты: %d\nПрирост: %s" % [roundi(v), _fmt_rate(float(rates[k]))]
		else:
			tip = "%s: %s\nПрирост: %s" % [titles[k], ("%.1f" % v) if absf(v - roundf(v)) >= 0.05 else ("%.0f" % v), _fmt_rate(float(rates[k]))]
		sig += "%s=%s|%s;" % [k, txt, tip]
		var entry: Dictionary = _chips.get(k, {}) as Dictionary
		var ctrl: Control = entry.get("ctrl") as Control
		if ctrl != null:
			if ctrl.get("value_text") != txt:
				ctrl.set("value_text", txt)
				ctrl.queue_redraw()
			ctrl.tooltip_text = tip
	if sig != _last_sig:
		_last_sig = sig
