extends Control
## Полотно древа технологий (рисуется кодом): карточки-узлы, линии-зависимости
## со стрелками, состояния «изучено / изучается / доступно / заблокировано»,
## стоимость, время и прогресс. Поддерживает прокрутку, Ctrl+колесо (масштаб),
## перетаскивание полотна и клик по карточке. Данные — data/tech_tree.json
## (через GameData), состояние — только чтение WorldState.

signal tech_clicked(tech_id: String)
signal zoom_changed(zoom: float)

const HudFx = preload("res://scripts/ui/hud_fx.gd")

const CARD_W: float = 252.0
const CARD_H: float = 166.0
const COL_GAP: float = 40.0
const ROW_GAP: float = 18.0
const PAD_X: float = 20.0
const PAD_TOP: float = 40.0
const PAD_BOTTOM: float = 16.0
## Максимум карточек в одном подстолбце: при 12 технологиях дерево
## раскладывается в 5×3 и целиком помещается в 1280×720 без прокрутки.
const MAX_ROWS: int = 3
const ZOOM_MIN: float = 0.75
const ZOOM_MAX: float = 1.45
## Короткие подписи ресурсов в строке стоимости карточки (полные названия не влезают:
## «железные слитки» -> «слитки»). Не влияет на данные и логику.
const COST_SHORT: Dictionary = {"iron_ingot": "слитки"}

const COL_RESEARCHED_BG: Color = Color("#102c25")
const COL_RESEARCHED_BORDER: Color = Color("#6fcf97")
const COL_ACTIVE_BG: Color = Color("#122b2c")
const COL_AVAILABLE_BG: Color = Color("#0f2537")
const COL_AVAILABLE_BORDER: Color = Color("#7fb6e8")
const COL_LOCKED_BG: Color = Color("#0b151f")
const COL_LOCKED_BORDER: Color = Color("#2b3a48")

var session: GameSession = null
var data: GameData = null
var player_id: int = 1

var _world: WorldState = null
var _rects: Dictionary = {}  # tech_id -> Rect2 (design coords)
var _cols: Array = []  # [{"level": int, "ids": Array, "x": float, "width": float}] — группы уровня
var _content: Rect2 = Rect2()
var _zoom: float = 1.0
var _offset: Vector2 = Vector2.ZERO
## Пока пользователь не масштабировал/не сдвигал полотно, вид автоматически
## подгоняется под размер области (контейнер может выдать окончательный размер не сразу).
var _view_fitted: bool = false
var _selected: String = ""
var _hover: String = ""
var _dragging: bool = false
var _drag_moved: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _sig: String = ""


func setup(p_session: GameSession, p_data: GameData, p_player: int = 1) -> void:
	session = p_session
	data = p_data
	player_id = p_player
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	custom_minimum_size = Vector2(0, 280)
	_build_layout()
	resized.connect(_on_resized)
	mouse_exited.connect(_on_mouse_exited)


func _build_layout() -> void:
	_rects.clear()
	_cols.clear()
	if data == null:
		return
	var by_level: Dictionary = {}
	for tid: String in data.tech_ids():
		var entry: Dictionary = data.tech_entry(tid)
		var lvl: int = int(entry.get("level", 1))
		if not by_level.has(lvl):
			by_level[lvl] = []
		(by_level[lvl] as Array).append(tid)
	var levels: Array = by_level.keys()
	levels.sort()
	var subcols: int = 0
	for li: int in range(levels.size()):
		var lvl2: int = int(levels[li])
		var ids: Array = by_level[lvl2] as Array
		var n_sub: int = maxi(1, int(ceil(float(ids.size()) / float(MAX_ROWS))))
		var group_x: float = PAD_X + float(subcols) * (CARD_W + COL_GAP)
		for si: int in range(n_sub):
			var sx: float = PAD_X + float(subcols + si) * (CARD_W + COL_GAP)
			for ri: int in range(MAX_ROWS):
				var idx: int = si * MAX_ROWS + ri
				if idx >= ids.size():
					break
				_rects[String(ids[idx])] = Rect2(sx, PAD_TOP + float(ri) * (CARD_H + ROW_GAP), CARD_W, CARD_H)
		var group_w: float = float(n_sub) * CARD_W + float(maxi(n_sub - 1, 0)) * COL_GAP
		_cols.append({"level": lvl2, "ids": ids, "x": group_x, "width": group_w})
		subcols += n_sub
	var total_w: float = PAD_X * 2.0 + float(subcols) * CARD_W + maxf(0.0, float(subcols - 1)) * COL_GAP
	var total_h: float = PAD_TOP + float(MAX_ROWS) * CARD_H + float(MAX_ROWS - 1) * ROW_GAP + PAD_BOTTOM
	_content = Rect2(0.0, 0.0, total_w, total_h)


func refresh(p_world: WorldState) -> void:
	_world = p_world
	if _world == null:
		return
	var parts: PackedStringArray = PackedStringArray()
	for tid: Variant in _rects.keys():
		var frac: float = _progress(String(tid))
		parts.append("%s:%s:%d" % [String(tid), _state(String(tid)), roundi(frac * 500.0)])
	parts.append(_selected)
	parts.append(_hover)
	var sig: String = "|".join(parts)
	if sig != _sig:
		_sig = sig
		queue_redraw()


func reset_view() -> void:
	if _content.size.x <= 0.0 or _content.size.y <= 0.0:
		return
	if size.x <= 1.0 or size.y <= 1.0:
		return
	_zoom = clampf(minf(1.0, minf((size.x - 10.0) / _content.size.x, (size.y - 10.0) / _content.size.y)), ZOOM_MIN, 1.0)
	_offset = Vector2.ZERO
	_clamp_offset()
	zoom_changed.emit(_zoom)
	queue_redraw()


## Вызывается при открытии окна: возвращаем авто-подгонку и масштаб по умолчанию.
func prepare_open() -> void:
	_view_fitted = false
	_zoom = 1.0
	_offset = Vector2.ZERO


func clear_selection() -> void:
	_selected = ""
	_hover = ""
	queue_redraw()


func _on_resized() -> void:
	if not _view_fitted:
		reset_view()
		return
	_clamp_offset()
	queue_redraw()


func _on_mouse_exited() -> void:
	if _hover != "" or _dragging:
		_hover = ""
		_dragging = false
		_drag_moved = false
		queue_redraw()


func _clamp_offset() -> void:
	if _content.size.x <= 0.0:
		return
	var cw: float = _content.size.x * _zoom
	var ch: float = _content.size.y * _zoom
	if cw <= size.x:
		_offset.x = (size.x - cw) * 0.5
	else:
		_offset.x = clampf(_offset.x, size.x - cw, 0.0)
	if ch <= size.y:
		_offset.y = (size.y - ch) * 0.5
	else:
		_offset.y = clampf(_offset.y, size.y - ch, 0.0)


func get_zoom() -> float:
	return _zoom


func zoom_by(factor: float, focus: Vector2 = Vector2(-1.0, -1.0)) -> void:
	_view_fitted = true
	var old: float = _zoom
	_zoom = clampf(_zoom * factor, ZOOM_MIN, ZOOM_MAX)
	if is_equal_approx(old, _zoom):
		return
	var f: Vector2 = focus
	if f.x < 0.0:
		f = size * 0.5
	var design: Vector2 = (f - _offset) / old
	_offset = f - design * _zoom
	_clamp_offset()
	zoom_changed.emit(_zoom)
	queue_redraw()


func _hit(pos: Vector2) -> String:
	var p: Vector2 = (pos - _offset) / _zoom
	for tid: Variant in _rects.keys():
		var r: Rect2 = _rects[tid] as Rect2
		if r.grow(2.0).has_point(p):
			return String(tid)
	return ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var dir: float = 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				if mb.ctrl_pressed:
					zoom_by(1.1 if dir > 0.0 else 1.0 / 1.1, mb.position)
				elif mb.shift_pressed:
					_view_fitted = true
					_offset.x += dir * 56.0
					_clamp_offset()
					queue_redraw()
				else:
					_view_fitted = true
					_offset.y += dir * 56.0
					_clamp_offset()
					queue_redraw()
				accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_dragging = true
				_drag_moved = false
			else:
				if _dragging and not _drag_moved:
					var tid: String = _hit(mb.position)
					_selected = tid
					_sig = ""
					refresh(_world)
					tech_clicked.emit(tid)
				_dragging = false
				_drag_moved = false
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_press_pos = mb.position
				_dragging = true
				_drag_moved = false
			else:
				_dragging = false
				_drag_moved = false
			accept_event()
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if _dragging and ((mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 or (mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE) != 0):
			if not _drag_moved and mm.position.distance_to(_press_pos) > 4.0:
				_drag_moved = true
			if _drag_moved:
				_view_fitted = true
				_offset += mm.relative
				_clamp_offset()
				queue_redraw()
			accept_event()
		else:
			var new_hover: String = _hit(mm.position)
			if new_hover != _hover:
				_hover = new_hover
				_sig = ""
				refresh(_world)


func _state(tid: String) -> String:
	if _world == null or data == null:
		return "locked"
	if _world.has_tech(tid, player_id):
		return "researched"
	if _world.active_research(player_id) == tid:
		return "active"
	for req: Variant in (data.tech_entry(tid).get("requires", []) as Array):
		if not _world.has_tech(String(req), player_id):
			return "locked"
	return "available"


func _progress(tid: String) -> float:
	if _world == null or data == null:
		return 0.0
	if _world.has_tech(tid, player_id):
		return 1.0
	if _world.active_research(player_id) == tid:
		var need: float = maxf(float(data.tech_entry(tid).get("time", 60.0)), 0.001)
		return clampf(_world.research_progress(player_id, tid) / need, 0.0, 1.0)
	return 0.0


func _body_font() -> Font:
	var f: Font = get_theme_font("font", "Label")
	return f if f != null else ThemeDB.fallback_font


func _fmt_num(v: float) -> String:
	if absf(v - roundf(v)) < 0.001:
		return str(roundi(v))
	return "%.1f" % v


func _fmt_cost(entry: Dictionary) -> String:
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	if cost.is_empty():
		return "бесплатно"
	var parts: PackedStringArray = PackedStringArray()
	if cost.has("research"):
		parts.append("%s иссл." % _fmt_num(float(cost["research"])))
	var keys: Array = cost.keys()
	keys.sort()
	for key: Variant in keys:
		var rid: String = String(key)
		if rid == "research":
			continue
		var title: String = String(COST_SHORT.get(rid, String(data.resource_entry(rid).get("title", rid)).to_lower()))
		parts.append("%s %s" % [title, _fmt_num(float(cost[key]))])
	return " · ".join(parts)


func _missing_reqs(tid: String) -> String:
	if _world == null or data == null:
		return ""
	var out: PackedStringArray = PackedStringArray()
	for req: Variant in (data.tech_entry(tid).get("requires", []) as Array):
		if not _world.has_tech(String(req), player_id):
			out.append(String(data.tech_entry(String(req)).get("title", String(req))))
	return ", ".join(out)


func _draw() -> void:
	# Фон полотна + сетка точек.
	var bg: StyleBoxFlat = StyleBoxFlat.new()
	bg.bg_color = Color("#07121b")
	bg.border_color = Color(0.914, 0.875, 0.776, 0.12)
	bg.set_border_width_all(1)
	bg.set_corner_radius_all(12)
	draw_style_box(bg, Rect2(0.0, 0.0, size.x, size.y))
	var step: float = 30.0
	var gy: float = 18.0
	while gy < size.y:
		var gx: float = 18.0
		while gx < size.x:
			draw_circle(Vector2(gx, gy), 1.0, Color(1.0, 1.0, 1.0, 0.035))
			gx += step
		gy += step
	if _content.size.x <= 0.0:
		return

	draw_set_transform(_offset, 0.0, Vector2(_zoom, _zoom))
	var font: Font = _body_font()

	# Дорожки уровней.
	for col_def: Dictionary in _cols:
		var cx: float = float(col_def.get("x", 0.0))
		var lane_w: float = float(col_def.get("width", CARD_W))
		var lane: StyleBoxFlat = StyleBoxFlat.new()
		lane.bg_color = Color(1.0, 1.0, 1.0, 0.018)
		lane.border_color = Color(1.0, 1.0, 1.0, 0.035)
		lane.set_border_width_all(1)
		lane.set_corner_radius_all(14)
		draw_style_box(lane, Rect2(cx - 14.0, 8.0, lane_w + 28.0, _content.size.y - 16.0))
		draw_string(font, Vector2(cx, 30.0), "УРОВЕНЬ %d" % int(col_def.get("level", 1)), HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(HudFx.C_MINT_DIM, 0.9))

	# Линии-зависимости со стрелками.
	for tid: Variant in _rects.keys():
		var entry: Dictionary = data.tech_entry(String(tid))
		for req: Variant in (entry.get("requires", []) as Array):
			var req_id: String = String(req)
			if not _rects.has(req_id):
				continue
			_draw_edge(_rects[req_id] as Rect2, _rects[tid] as Rect2, String(tid))

	# Карточки.
	for tid2: Variant in _rects.keys():
		_draw_card(String(tid2), _rects[tid2] as Rect2, font)

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_edge(src: Rect2, dst: Rect2, dst_id: String) -> void:
	var st: String = _state(dst_id)
	var col: Color = Color("#4c5d6e")
	var width: float = 2.2
	if st == "researched":
		col = Color("#6fcf97")
		width = 2.6
	elif st == "active":
		col = HudFx.C_MINT
		width = 2.8
	elif st == "available":
		col = Color("#7fb6e8")
		width = 2.6
	var start: Vector2
	var end: Vector2
	var c1: Vector2
	var c2: Vector2
	if dst.position.x > src.position.x:
		start = src.position + Vector2(src.size.x, src.size.y * 0.5)
		end = dst.position + Vector2(0.0, dst.size.y * 0.5)
		c1 = start + Vector2(COL_GAP * 0.55, 0.0)
		c2 = end - Vector2(COL_GAP * 0.55, 0.0)
	else:
		start = src.position + Vector2(src.size.x * 0.5, src.size.y)
		end = dst.position + Vector2(dst.size.x * 0.5, 0.0)
		c1 = start + Vector2(0.0, ROW_GAP * 0.9)
		c2 = end - Vector2(0.0, ROW_GAP * 0.9)
	# Тень линии, затем сама линия.
	var pts: PackedVector2Array = PackedVector2Array()
	var shadow: PackedVector2Array = PackedVector2Array()
	var steps: int = 26
	for i: int in range(steps + 1):
		var t: float = float(i) / float(steps)
		var p: Vector2 = start.bezier_interpolate(c1, c2, end, t)
		pts.append(p)
		shadow.append(p + Vector2(0.0, 2.5))
	draw_polyline(shadow, Color(0.0, 0.0, 0.0, 0.4), width + 2.0, true)
	draw_polyline(pts, col, width, true)
	# Наконечник стрелки.
	var dir: Vector2 = (end - pts[pts.size() - 2]).normalized()
	var side: Vector2 = Vector2(-dir.y, dir.x)
	draw_colored_polygon(PackedVector2Array([end + dir * 5.0, end - dir * 8.0 + side * 6.0, end - dir * 8.0 - side * 6.0]), col)
	# Гнездо у источника.
	draw_circle(start, 5.0, Color("#07121b"))
	draw_arc(start, 5.0, 0.0, TAU, 18, col, 2.0, true)


func _draw_badge(font: Font, text: String, right_x: float, y: float, bg: Color, fg: Color, border: Color) -> void:
	var tw: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
	var bw: float = tw + 16.0
	var bh: float = 19.0
	var r: Rect2 = Rect2(right_x - bw, y, bw, bh)
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	draw_style_box(sb, r)
	draw_string(font, Vector2(r.position.x + 8.0, r.position.y + 13.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, fg)


func _draw_card(tid: String, r: Rect2, font: Font) -> void:
	if data == null:
		return
	var entry: Dictionary = data.tech_entry(tid)
	var st: String = _state(tid)
	var hovered: bool = tid == _hover
	var selected: bool = tid == _selected
	var bg: Color = COL_AVAILABLE_BG
	var border: Color = COL_AVAILABLE_BORDER
	var accent: Color = HudFx.C_MINT
	var badge_text: String = "ДОСТУПНО"
	var badge_bg: Color = Color("#1b3e5c")
	var badge_fg: Color = Color("#cfe9ff")
	var badge_border: Color = Color("#4f88b3")
	match st:
		"researched":
			bg = COL_RESEARCHED_BG
			border = COL_RESEARCHED_BORDER
			accent = Color("#8fe3b0")
			badge_text = "ИЗУЧЕНО"
			badge_bg = Color("#1d5540")
			badge_fg = Color("#c9f7dd")
			badge_border = Color("#5bb98a")
		"active":
			bg = COL_ACTIVE_BG
			border = HudFx.C_MINT
			accent = HudFx.C_MINT
			badge_text = "ИЗУЧАЕТСЯ"
			badge_bg = HudFx.C_MINT
			badge_fg = UiTheme.INK
			badge_border = HudFx.C_MINT
		"locked":
			bg = COL_LOCKED_BG
			border = COL_LOCKED_BORDER
			accent = Color("#7d8b99")
			badge_text = "ЗАБЛОКИРОВАНО"
			badge_bg = Color("#18232e")
			badge_fg = Color("#8b9aab")
			badge_border = Color("#33424f")
	if hovered:
		bg = bg.lightened(0.07)
		border = border.lightened(0.2)
	if selected:
		border = HudFx.C_MINT

	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2 if (st == "active" or selected) else 1)
	sb.set_corner_radius_all(11)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.35)
	sb.shadow_size = 8
	sb.shadow_offset = Vector2(0.0, 4.0)
	draw_style_box(sb, r)

	var x0: float = r.position.x + 16.0
	var y0: float = r.position.y
	var right: float = r.position.x + r.size.x - 14.0

	# Кружок-состояние.
	var c: Vector2 = Vector2(x0 + 8.0, y0 + 22.0)
	draw_circle(c, 8.0, accent)
	if st == "researched":
		draw_polyline(PackedVector2Array([c + Vector2(-3.6, 0.2), c + Vector2(-0.8, 3.0), c + Vector2(4.0, -2.8)]), Color("#0b1f18"), 2.2, true)
	elif st == "active":
		draw_arc(c, 4.6, 0.0, TAU, 18, UiTheme.INK, 1.6, true)
		draw_line(c, c + Vector2(0.0, -3.2), UiTheme.INK, 1.6, true)
		draw_line(c, c + Vector2(2.4, 1.4), UiTheme.INK, 1.6, true)
	elif st == "available":
		draw_line(c + Vector2(-4.0, 0.0), c + Vector2(4.0, 0.0), UiTheme.INK, 2.0, true)
		draw_line(c + Vector2(0.0, -4.0), c + Vector2(0.0, 4.0), UiTheme.INK, 2.0, true)
	else:
		draw_rect(Rect2(c + Vector2(-4.5, -1.0), Vector2(9.0, 6.5)), Color("#0b151f"))
		draw_arc(c + Vector2(0.0, -1.0), 3.2, PI, TAU, 14, Color("#0b151f"), 1.8, true)
	draw_string(font, Vector2(x0 + 22.0, y0 + 26.0), "УРОВЕНЬ %d" % int(entry.get("level", 1)), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(accent, 0.95))
	_draw_badge(font, badge_text, right, y0 + 11.0, badge_bg, badge_fg, badge_border)

	# Название.
	var title: String = String(entry.get("title", tid))
	var title_col: Color = UiTheme.TEXT if st != "locked" else Color("#b9c2cc")
	draw_string(font, Vector2(x0, y0 + 52.0), title, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 32.0, 18, title_col)

	# Описание (до 3 строк).
	var desc: String = String(entry.get("description", ""))
	draw_multiline_string(font, Vector2(x0, y0 + 71.0), desc, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 32.0, 11, 3, Color(UiTheme.TEXT_DIM, 0.95))

	# Разделитель.
	draw_line(Vector2(x0, y0 + 108.0), Vector2(right, y0 + 108.0), Color(0.914, 0.875, 0.776, 0.1), 1.0)

	# Стоимость и время.
	draw_string(font, Vector2(x0, y0 + 127.0), "Стоимость: " + _fmt_cost(entry), HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 64.0, 11, Color(UiTheme.TEXT, 0.9) if st != "locked" else Color("#9aa7b4"))
	draw_string(font, Vector2(x0, y0 + 127.0), "%.0f с" % float(entry.get("time", 0.0)), HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 30.0, 11, Color(accent, 0.95))

	# Подсказка/требование и процент.
	var frac: float = _progress(tid)
	var hint: String = ""
	var hint_col: Color = UiTheme.TEXT_DIM
	var pct_text: String = ""
	match st:
		"researched":
			hint = "Изучено"
			hint_col = Color("#8fe3b0")
			pct_text = "100%"
		"active":
			var need: float = maxf(float(entry.get("time", 60.0)), 0.001)
			var done: float = _world.research_progress(player_id, tid) if _world != null else 0.0
			hint = "Идёт изучение: %.1f / %.1f" % [done, need]
			hint_col = UiTheme.TEXT
			pct_text = "%d%%" % clampi(roundi(frac * 100.0), 1, 100)
		"locked":
			var miss: String = _missing_reqs(tid)
			hint = "Нужно: " + miss
			hint_col = Color(UiTheme.WARN, 0.95)
		_:
			if _world != null and _world.active_research(player_id) != "":
				hint = "После завершения текущего исследования"
				hint_col = Color(UiTheme.TEXT_DIM, 0.95)
			else:
				hint = "Нажмите, чтобы начать изучение"
				hint_col = Color("#9fd0ff")
	draw_string(font, Vector2(x0, y0 + 145.0), hint, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 70.0, 11, hint_col)
	if pct_text != "":
		draw_string(font, Vector2(x0, y0 + 145.0), pct_text, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 30.0, 11, accent)

	# Шкала прогресса.
	var track: Rect2 = Rect2(x0, y0 + 153.0, r.size.x - 32.0, 8.0)
	var track_sb: StyleBoxFlat = StyleBoxFlat.new()
	track_sb.bg_color = Color("#050d15")
	track_sb.border_color = Color(1.0, 1.0, 1.0, 0.07)
	track_sb.set_border_width_all(1)
	track_sb.set_corner_radius_all(4)
	draw_style_box(track_sb, track)
	if frac > 0.0:
		var fill_w: float = maxf(3.0, track.size.x * frac)
		var fill_sb: StyleBoxFlat = StyleBoxFlat.new()
		fill_sb.bg_color = accent
		fill_sb.set_corner_radius_all(4)
		draw_style_box(fill_sb, Rect2(track.position, Vector2(fill_w, track.size.y)))
