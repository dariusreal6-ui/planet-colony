extends Control
## Кликабельная шкала текущего исследования в верхней панели HUD.
## Рисуется кодом (без вложенных Label/ProgressBar), чтобы шкала была компактной,
## читаемой и кликабельной целиком. Сигнал open_requested открывает древо технологий.
## Только чтение WorldState; команды не отправляет.

signal open_requested

const HudFx = preload("res://scripts/ui/hud_fx.gd")

var session: GameSession = null
var data: GameData = null
var _active: String = ""
var _frac: float = 0.0
var _done: float = 0.0
var _need: float = 1.0
var _pct: int = 0
var _hover_amt: float = 0.0:
	set(value):
		_hover_amt = value
		queue_redraw()
var _hover_tween: Tween = null


func setup(p_session: GameSession, p_data: GameData) -> void:
	session = p_session
	data = p_data
	custom_minimum_size = Vector2(292, 46)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	tooltip_text = "Открыть древо технологий"
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(queue_redraw)
	refresh()


var _last_sig: String = ""


func refresh() -> void:
	var world: WorldState = session.world if session != null else null
	if world == null or data == null:
		return
	var active: String = world.active_research(1)
	_active = active
	var tip: String = ""
	if active == "":
		_frac = 0.0
		_done = 0.0
		_need = 1.0
		_pct = 0
		tip = "Исследование не выбрано. Нажмите, чтобы открыть древо технологий и выбрать."
	else:
		var entry: Dictionary = data.tech_entry(active)
		_need = maxf(float(entry.get("time", 60.0)), 0.001)
		_done = world.research_progress(1, active)
		_frac = clampf(_done / _need, 0.0, 1.0)
		_pct = clampi(roundi(_frac * 100.0), 1, 100)
		tip = "%s — %d%%\nПрогресс %.1f / %.1f с работы исследователей." % [
			String(entry.get("title", active)), _pct, _done, _need]
		if world.has_method("get_research_queue"):
			var q: Array = world.call("get_research_queue", 1) as Array
			if q.size() > 1:
				tip += "\nВ очереди ещё: %d" % (q.size() - 1)
		tip += "\nНажмите, чтобы открыть древо технологий."
	# Перерисовываем только когда изменилось целое число процентов/название:
	# шкала не мигает каждый кадр, а тултип не пересобирается впустую.
	var sig: String = "%s|%d|%d|%d" % [active, _pct, roundi(_done * 10.0), roundi(_need)]
	if sig == _last_sig:
		return
	_last_sig = sig
	tooltip_text = tip
	queue_redraw()


func _on_mouse_entered() -> void:
	_tween_hover(1.0)


func _on_mouse_exited() -> void:
	_tween_hover(0.0)


func _tween_hover(target: float) -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = create_tween()
	_hover_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(self, "_hover_amt", target, 0.12)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			open_requested.emit()
			accept_event()


func _body_font() -> Font:
	var f: Font = get_theme_font("font", "Label")
	return f if f != null else ThemeDB.fallback_font


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	var t: float = clampf(_hover_amt, 0.0, 1.0)
	var bg: Color = Color("#0d1e28").lerp(Color("#16313c"), t)
	var border: Color = HudFx.C_BORDER.lerp(HudFx.C_MINT, t)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	draw_style_box(sb, Rect2(0.0, 0.0, w, h))
	# Мягкое золотое свечение под рамкой при наведении.
	if t > 0.01:
		var glow: StyleBoxFlat = StyleBoxFlat.new()
		glow.bg_color = Color(HudFx.C_MINT, 0.0)
		glow.border_color = Color(HudFx.C_MINT, 0.28 * t)
		glow.set_border_width_all(2)
		glow.set_corner_radius_all(11)
		draw_style_box(glow, Rect2(-2.0, -2.0, w + 4.0, h + 4.0))

	var font: Font = _body_font()
	var x0: float = 12.0
	if _active == "":
		draw_string(font, Vector2(x0, 21.0), "Исследование не выбрано", HORIZONTAL_ALIGNMENT_LEFT, w - 12.0, 14, Color(HudFx.C_TEXT, 0.92))
		draw_string(font, Vector2(x0, 21.0), "выбрать в древе ›", HORIZONTAL_ALIGNMENT_RIGHT, w - 24.0, 12, HudFx.C_DIM.lerp(HudFx.C_MINT, t))
		_draw_track(Rect2(x0, 28.0, w - 24.0, 10.0), 0.0, false)
		return

	var entry: Dictionary = data.tech_entry(_active) if data != null else {}
	var title: String = String(entry.get("title", _active))
	# Только название текущей технологии + заполняющаяся шкала (1–100%). Без очков и кнопки «Древо».
	draw_string(font, Vector2(x0, 21.0), title, HORIZONTAL_ALIGNMENT_LEFT, w - 92.0, 14, HudFx.C_TEXT)
	draw_string(font, Vector2(x0, 21.0), "%d%%" % _pct, HORIZONTAL_ALIGNMENT_RIGHT, w - 24.0, 15, HudFx.C_MINT)
	_draw_track(Rect2(x0, 28.0, w - 24.0, 10.0), _frac, true)


func _draw_track(rect: Rect2, frac: float, active: bool) -> void:
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = Color("#07131b")
	track.border_color = Color(1.0, 1.0, 1.0, 0.07)
	track.set_border_width_all(1)
	track.set_corner_radius_all(5)
	draw_style_box(track, rect)
	if not active:
		return
	var fw: float = maxf(3.0, rect.size.x * clampf(frac, 0.0, 1.0))
	var fill: StyleBoxFlat = StyleBoxFlat.new()
	fill.bg_color = HudFx.C_MINT
	fill.set_corner_radius_all(5)
	draw_style_box(fill, Rect2(rect.position, Vector2(fw, rect.size.y)))
	if fw > 14.0:
		draw_line(rect.position + Vector2(6.0, 2.0), rect.position + Vector2(fw - 6.0, 2.0), Color(1.0, 1.0, 1.0, 0.3), 1.0)
