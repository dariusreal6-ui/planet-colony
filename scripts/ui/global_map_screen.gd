class_name GlobalMapScreen
extends Control

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Глобальная карта планеты (этап 6, фаза визуала): гексагональная сетка секторов
## (этап 4 — аксиальные координаты HexGrid, pointy-top гексы, процедурная заливка
## биомным цветом и детерминированными пятнами), цвет границы по фракции владельца,
## маркер поселения, туман (неразведанные сектора затемнены), подпись под курсором.
## Карта занимает не менее 70% высоты окна (MAP_FILL_H = 0.80). Меню ПКМ строится ТОЛЬКО из
## session.commands.query_actions(player, sector):
## UI не решает, что доступно — только показывает {action, enabled, reason} и отправляет
## выбранное действие командой в CommandQueue (мир меняется только командами).
## Отрисовка и меню НИЧЕГО не пишут в WorldState.

signal enter_colony_requested(sector_id: int)
signal back_requested

## Этап 4: карта планеты занимает 88% высоты окна (требование — не менее 70%).
const MAP_FILL_H: float = 0.88
## И по ширине не выходит за 96% окна.
const MAP_FILL_W: float = 0.96
const HUD_HEIGHT: int = 54
const ZOOM_MIN: float = 0.7
const ZOOM_MAX: float = 2.5
const ZOOM_STEP: float = 1.15
const LOCAL_PLAYER: int = 1

## Подписи действий меню ПКМ (тексты интерфейса; доступность — из query_actions).
const ACTION_TITLES: Dictionary = {
	"found_settlement": "Основать поселение",
	"explore": "Разведать",
	"enter_colony": "Войти в поселение",
	"rename_settlement": "Переименовать",
	"send_resources": "Отправить ресурсы",
	"destroy_settlement": "Уничтожить поселение",
	"invade_settlement": "Атаковать",
	"loot_settlement": "Разграбить",
	"set_alliance": "Предложить союз",
	"travel": "Отправить выбранных колонистов",
}

const REASON_TITLES: Dictionary = {
	"too_close": "слишком далеко от своих поселений",
	"sector_occupied": "сектор уже занят",
	"sector_owned": "сектор принадлежит другому",
	"not enough resources": "не хватает ресурсов",
	"explored": "уже разведано",
	"defenders_alive": "живы защитники",
	"loot_cooldown": "кулдаун после грабежа",
	"no colonists": "выберите колонистов в поселении",
	"not explored": "сектор ещё не разведан",
	"logistics_not_implemented": "логистика ещё не реализована",
	"alliances_not_implemented": "союзы ещё не реализованы",
	"combat_not_ready": "бой ещё не готов",
}

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"
var selection: SelectionModel = null
## Хост видов: переключение без загрузки (карта <-> поселение).
var view_host = null
## Настройки игры (клавиши). null — значения по умолчанию.
var settings: GameSettings = null

var _canvas: Control = null
var _hud: PanelContainer = null
var _hud_label: Label = null
var _hint: Label = null
var _title: Label = null
var _map_panel: PanelContainer = null
var _map_list: VBoxContainer = null
## Меню ПКМ: сектор, список действий (из query_actions) и пункты (кнопки).
var _menu: PanelContainer = null
var _menu_box: VBoxContainer = null
var _menu_items: Array[Dictionary] = []
var _menu_sector: int = -1
var _menu_confirm_action: String = ""
var _rename_edit: LineEdit = null
var _rename_colony: int = 0

## Панель времени — та же, что в виде поселения (TimePanel): одна точка управления темпом.
var _time_panel: TimePanel = null
## Короткая подсказка с причиной (например, почему нельзя войти в поселение).
var _notice_text: String = ""
var _notice_until: float = -1.0
var _notice_is_error: bool = true
## Есть ли фокус у окна: при потере фокуса мир стоит, темп не меняется.
var _window_focused: bool = true

var _selected_sector: int = -1
## Сектор, из которого пришли на карту (куда вернуться по Esc).
var _back_sector: int = -1
var _hover_sector: int = -1
var _hover_pos: Vector2 = Vector2.ZERO
var _cam_pan: Vector2 = Vector2.ZERO
var _zoom: float = 1.0
var _dragging: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _last_click_sector: int = -1
var _last_click_time: float = -100.0
var _now: float = 0.0
## Этап 4: общий ValueNoise карты (один на seed планеты) — пятна на гексах (вид).
var _noise_cache_seed: int = -1
var _noise_cache: ValueNoise = null


func setup(p_session: GameSession, p_faction: String = "human", p_selection: SelectionModel = null) -> void:
	session = p_session
	data = session.data
	faction_id = p_faction if p_faction != "" else "human"
	selection = p_selection if p_selection != null else SelectionModel.new()
	if _selected_sector < 0 and session.world.planet != null:
		_selected_sector = session.world.planet.capital_sector_id


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if session == null or _canvas != null:
		return

	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_on_map_input)
	add_child(_canvas)

	_hud = PanelContainer.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_hud.custom_minimum_size = Vector2(0, HUD_HEIGHT)
	add_child(_hud)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	_hud.add_child(row)

	_title = UiTheme.label("Карта планеты", 18, UiTheme.ACCENT)
	row.add_child(_title)

	_hud_label = UiTheme.label("", 16, UiTheme.TEXT)
	_hud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hud_label.clip_text = true
	_hud_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(_hud_label)

	# Панель времени — та же, что в поселении (одна точка управления темпом).
	_time_panel = TimePanel.new()
	_time_panel.setup(session)
	row.add_child(_time_panel)

	var to_colony: Button = UiTheme.button("В поселение", 36)
	to_colony.custom_minimum_size = Vector2(140, 36)
	to_colony.focus_mode = Control.FOCUS_NONE
	to_colony.pressed.connect(_on_enter_pressed)
	row.add_child(to_colony)

	var back_btn: Button = UiTheme.button("В меню", 36)
	back_btn.custom_minimum_size = Vector2(120, 36)
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	row.add_child(back_btn)

	# --- Список секторов (вид) ---
	_map_panel = PanelContainer.new()
	_map_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_map_panel.offset_left = -252.0
	_map_panel.offset_top = float(HUD_HEIGHT) + 8.0
	_map_panel.offset_right = -8.0
	_map_panel.offset_bottom = 420.0
	add_child(_map_panel)
	_map_list = VBoxContainer.new()
	_map_list.add_theme_constant_override("separation", 4)
	_map_panel.add_child(_map_list)

	_hint = UiTheme.label("", 14, UiTheme.TEXT_DIM)
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.offset_left = 8.0
	_hint.offset_right = -8.0
	_hint.offset_top = -30.0
	_hint.offset_bottom = -8.0
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_hint)
	# Подсказки управления можно скрыть (Настройки → Интерфейс).
	_hint.visible = settings == null or settings.show_map_hints

	_refresh_list()
	_update_hud()


func _process(delta: float) -> void:
	if session == null:
		return
	# Скрытая карта мир не двигает: симуляцию ведёт видимый вид.
	if not is_visible_in_tree():
		return
	# Окно потеряло фокус (свёрнуто): мир стоит, темп не меняется, кадры не копятся.
	# Исключение (этап 7): в сетевой партии тик идёт по барьеру Net даже без фокуса.
	if not _window_focused and not NetRefHelper.network_game_active():
		return
	_now += delta
	session.update(delta)
	_update_hud()
	if _canvas != null:
		_canvas.queue_redraw()


## Потеря/возврат фокуса окна: мир, часы и скорость НЕ меняются; накопленное
## время кадров отбрасывается, чтобы после возврата не было рывка.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_window_focused = false
		_dragging = false
		_last_click_time = -100.0
		if session != null:
			session.discard_pending()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_window_focused = true
		_last_click_time = -100.0
		if session != null:
			session.discard_pending()


# ---------------------------------------------------------------- Координаты карты

## Размер окна в пикселях: размер канваса, а если его ещё нет (headless) — окно.
func _view_size() -> Vector2:
	var v: Vector2 = _canvas.size if _canvas != null else Vector2.ZERO
	if v.x <= 1.0 or v.y <= 1.0:
		v = get_viewport_rect().size
	if v.x <= 1.0 or v.y <= 1.0:
		v = Vector2(1280.0, 720.0)
	return v


## Этап 4: радиус описанной окружности гекса (s). Подбирается так, чтобы вся карта
## целиком занимала MAP_FILL_H (80%) высоты окна, но не шире MAP_FILL_W (92%).
## Масштаб колесом (_zoom) умножает размер.
func _hex_radius() -> float:
	if session == null or session.world == null or session.world.planet == null:
		return 32.0
	var planet: Planet = session.world.planet
	if planet.sectors.is_empty():
		return 32.0
	var unit: Vector2 = HexGrid.bounds(planet.hexes(), 1.0).size
	var vs: Vector2 = _view_size()
	var avail_h: float = maxf(vs.y * MAP_FILL_H, 120.0)
	var avail_w: float = maxf(vs.x * MAP_FILL_W, 120.0)
	var s: float = minf(avail_h / maxf(unit.y, 0.001), avail_w / maxf(unit.x, 0.001))
	return maxf(16.0, s * _zoom)


## Точка экрана, в которую попадает центр габаритов карты (с учётом HUD и панорамы).
func _hex_origin() -> Vector2:
	var vs: Vector2 = _view_size()
	return Vector2(vs.x * 0.5, vs.y * 0.5 + float(HUD_HEIGHT) * 0.5) + _cam_pan


## Центр гекса сектора на экране.
func _sector_center(sector: Sector) -> Vector2:
	var planet: Planet = session.world.planet
	var s: float = _hex_radius()
	var mid: Vector2 = HexGrid.bounds(planet.hexes(), s).get_center()
	return _hex_origin() + HexGrid.to_pixel(sector.hex_pos, s) - mid


## Габаритный прямоугольник гекса сектора (используется для проверки видимости и тестами).
func _sector_rect(sector: Sector) -> Rect2:
	var hs: Vector2 = HexGrid.hex_size_px(_hex_radius())
	return Rect2(_sector_center(sector) - hs * 0.5, hs)


## Сектор под точкой экрана: обратное преобразование пиксели -> аксиальные координаты.
func _sector_at(pos: Vector2) -> int:
	if session == null or session.world == null or session.world.planet == null:
		return -1
	var planet: Planet = session.world.planet
	var s: float = _hex_radius()
	var mid: Vector2 = HexGrid.bounds(planet.hexes(), s).get_center()
	var local: Vector2 = pos - _hex_origin() + mid
	var hex: Vector2i = HexGrid.from_pixel(local, s)
	var sector: Sector = planet.sector_at_hex(hex)
	return sector.id if sector != null else -1


func _clamp_pan() -> void:
	if _canvas == null or session == null or session.world == null or session.world.planet == null:
		return
	var planet: Planet = session.world.planet
	var vs: Vector2 = _view_size()
	var half: Vector2 = HexGrid.bounds(planet.hexes(), _hex_radius()).size * 0.5
	var lim: Vector2 = Vector2(maxf(half.x, vs.x * 0.3), maxf(half.y, vs.y * 0.3))
	_cam_pan.x = clampf(_cam_pan.x, -lim.x, lim.x)
	_cam_pan.y = clampf(_cam_pan.y, -lim.y, lim.y)


# ---------------------------------------------------------------- HUD

func _update_hud() -> void:
	if _hud_label == null or session == null:
		return
	var w: WorldState = session.world
	var clock: GameClock = session.clock
	var world_seed: int = w.planet.seed_value if w.planet != null else 0
	var cal: Dictionary = GameCalendar.info(data, world_seed, w.tick)
	# Время на HUD одно и то же на карте и в колонии: «Пн 06:25» + год и сезон.
	var head: String = "%s   •   год %d, %s   •   %s   •   %s" % [
		String(cal.get("clock", "")), int(cal.get("year", 1)), String(cal.get("season", "")),
		GameCalendar.phase_label(cal), String(cal.get("weather", ""))]
	if settings != null and settings.debug_mode:
		head += "   •   tick %d   •   seed %d   •   hash %d" % [w.tick, world_seed, w.state_hash()]
	_hud_label.text = "%s   •   %s   •   секторов %d" % [head, TimePanel.speed_text(clock), w.planet.sectors.size()]
	if _hint != null:
		var note: String = notice_text()
		if note != "":
			_hint.text = ("Нельзя войти в поселение: " if _notice_is_error else "") + note
		else:
			if selection != null and not selection.is_empty():
				_hint.text = "Выбрано колонистов: %d   •   ЛКМ — отправить отряд в сектор   •   ПКМ — действия   •   Tab — назад   •   Esc — меню" % selection.selected.size()
			else:
				_hint.text = "ЛКМ — сектор   •   двойной клик / Enter — войти   •   ПКМ — действия   •   Tab — назад   •   Esc — меню игры   •   Space пауза   •   −/= скорость   •   колесо — масштаб   •   СКМ — сдвиг"
	if _title != null:
		_title.text = "Карта планеты"


## Короткая подсказка с причиной (показывается несколько секунд).
func notice(reason: String, seconds: float = 3.0) -> void:
	_notice_text = reason
	_notice_is_error = true
	_notice_until = _now + seconds
	_update_hud()


## Информационное сообщение без префикса ошибки (успешная отправка отряда).
func notice_info(reason: String, seconds: float = 3.0) -> void:
	_notice_text = reason
	_notice_is_error = false
	_notice_until = _now + seconds
	_update_hud()


## Текущая подсказка ("" — нет активной). Для тестов и HUD.
func notice_text() -> String:
	if _notice_text == "" or _now > _notice_until:
		return ""
	return _notice_text


func _refresh_list() -> void:
	if _map_list == null or session == null:
		return
	for ch: Node in _map_list.get_children():
		_map_list.remove_child(ch)
		ch.queue_free()
	var head_lbl: Label = UiTheme.label("Сектора", 14, UiTheme.ACCENT)
	_map_list.add_child(head_lbl)
	var w: WorldState = session.world
	for sec: Sector in w.planet.sectors:
		var known: bool = w.is_sector_known(LOCAL_PLAYER, sec.id)
		var colony: Colony = w.colony_in_sector(sec.id)
		var parts: Array[String] = ["%d." % (sec.id + 1)]
		# v17: неразведанный сектор — без биома/колонии/подписей.
		if not known:
			parts.append("Неизвестно")
		else:
			parts.append(String(data.biome_entry(sec.biome).get("title", sec.biome)))
			if colony != null:
				var fid: String = VisualAssets.faction_for_owner(w, colony.owner, faction_id)
				parts.append("%s — %s" % [String(data.faction_title(fid)), colony.name if colony.name != "" else "поселение"])
		var b: Button = Button.new()
		b.text = "  ".join(parts)
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(228, 28)
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.disabled = not known and sec.owner != LOCAL_PLAYER
		var sid: int = sec.id
		b.pressed.connect(func() -> void: select_sector(sid))
		_map_list.add_child(b)
	var total: int = w.planet.sectors.size()
	if total > 7:
		# Кнопки идут после заголовка «Сектора», поэтому седьмая кнопка — child 7.
		_map_list.get_child(7).visible = false


## Выбрать сектор (вид): без изменения мира.
func select_sector(sector_id: int) -> void:
	_selected_sector = sector_id
	if _canvas != null:
		_canvas.queue_redraw()


# ---------------------------------------------------------------- Отрисовка

## Замкнутый контур гекса (точки полигона + первая в конце): draw_polyline в Godot 4
## сам не замыкает фигуру.
func _hex_outline(pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in pts:
		out.append(p)
	if not pts.is_empty():
		out.append(pts[0])
	return out


## Этап 4: процедурный цвет гекса — биомный цвет с детерминированной поправкой
## яркости (без глобальных rand; от seed и координат гекса) и мягкими пятнами
## (ValueNoise в координатах гекса — не зависят от панорамы и масштаба).
## Ничего не пишет в мир: это вид.
func _hex_fill(sec: Sector, world_seed: int) -> Color:
	var base: Color = VisualAssets.biome_color(data, sec.biome)
	var n: ValueNoise = _map_noise(world_seed)
	# Гексагональные координаты в пикселях при s = 1: пятна плавно переходят
	# с гекса на соседний гекс и не «плывут» при сдвиге камеры.
	var hp: Vector2 = HexGrid.to_pixel(sec.hex_pos, 1.0)
	var blot: float = n.fbm(hp.x * 0.22, hp.y * 0.22, 3)
	var tint: float = (blot - 0.5) * 0.32
	var shade: float = 0.94 + float(VisualAssets.variant_for(world_seed, sec.hex_pos.x, sec.hex_pos.y, sec.id)) * 0.03
	var c: Color = base.lightened(clampf(tint * 0.6, 0.0, 0.25)) if tint >= 0.0 else base.darkened(clampf(-tint * 0.6, 0.0, 0.25))
	return Color(clampf(c.r * shade, 0.0, 1.0), clampf(c.g * shade, 0.0, 1.0), clampf(c.b * shade, 0.0, 1.0), 1.0)


func _map_noise(world_seed: int) -> ValueNoise:
	if _noise_cache == null or _noise_cache_seed != world_seed:
		_noise_cache = ValueNoise.new(world_seed ^ 0x51ED)
		_noise_cache_seed = world_seed
	return _noise_cache


func _draw_map() -> void:
	if session == null or _canvas == null:
		return
	var gs: Control = _canvas
	gs.draw_rect(Rect2(Vector2.ZERO, gs.size), Color("#060910"))
	var w: WorldState = session.world
	var planet: Planet = w.planet
	if planet == null:
		return
	var world_seed: int = planet.seed_value
	var view: Rect2 = Rect2(Vector2.ZERO, gs.size)
	var s: float = _hex_radius()
	var bw: float = float((data.visual_cfg("map", {}) as Dictionary).get("border_width", 4))
	var font: Font = ThemeDB.fallback_font

	for sec: Sector in planet.sectors:
		var rect: Rect2 = _sector_rect(sec)
		if not view.intersects(rect):
			continue
		var known: bool = w.is_sector_known(LOCAL_PLAYER, sec.id)
		var center: Vector2 = _sector_center(sec)
		var pts: PackedVector2Array = HexGrid.polygon(center, s)
		var outline: PackedVector2Array = _hex_outline(pts)

		# --- v17: разведанный гекс — биомный цвет; неразведанный — тёмный туман без
		# биома/владельца/поселения/подписей. ---
		if known:
			gs.draw_colored_polygon(pts, _hex_fill(sec, world_seed))
		else:
			gs.draw_colored_polygon(pts, Color("#0b0907"))
			gs.draw_polyline(outline, Color("#2e261c"), 1.5, true)

		# --- Граница фракции владельца (цвет из factions.json) ---
		if known and sec.owner != 0:
			var fid: String = VisualAssets.faction_for_owner(w, sec.owner, faction_id)
			gs.draw_polyline(outline, data.faction_color(fid), bw, true)
			gs.draw_polyline(outline, Color(UiTheme.PANEL_BORDER, 0.55), 1.0, true)

		# --- Поселение: тень + маркер + имя ---
		var colony: Colony = w.colony_in_sector(sec.id)
		if colony != null:
			var fid2: String = VisualAssets.faction_for_owner(w, colony.owner, faction_id)
			var col: Color = data.faction_color(fid2)
			gs.draw_texture_rect(VisualAssets.shadow_texture(48, 18), Rect2(center + Vector2(-22.0, 8.0), Vector2(44, 16)), false)
			var mk: Texture2D = VisualAssets.marker_texture(col)
			gs.draw_texture_rect(mk, Rect2(center - Vector2(18, 18), Vector2(36, 36)), false)
			gs.draw_string(font, Vector2(center.x - 110.0, center.y + maxf(46.0, s * 0.68)),
				colony.name if colony.name != "" else "Поселение %d" % colony.id, HORIZONTAL_ALIGNMENT_CENTER,
				220.0, 13, Color("#f0dca8"))
		# --- Этап D: на гексе видны колонисты (цветные точки фракций) и постройки (квадраты) ---
		if known:
			_draw_sector_occupants(gs, center, sec, w, colony)

		# --- Подписи сектора: номер по центру гекса (раньше стоял в углу
		# габаритного квадрата и «выпадал» из шестиугольника) ---
		var num_text: String = ("★ %d" % (sec.id + 1)) if sec.is_capital else "%d" % (sec.id + 1)
		if not known:
			num_text = "?"
		gs.draw_string(font, Vector2(center.x - 100.0, center.y - maxf(20.0, s * 0.45)),
			num_text, HORIZONTAL_ALIGNMENT_CENTER, 200.0, 15, Color(1, 1, 1, 0.85) if known else Color("#7d735f"))
		if sec.id == _selected_sector:
			gs.draw_polyline(_hex_outline(HexGrid.polygon(center, s + 2.0)), Color.WHITE, 2.5, true)
		if sec.id == _hover_sector:
			gs.draw_polyline(outline, Color(UiTheme.ACCENT, 0.9), 2.0, true)

	# --- Подсказка под курсором ---
	if _hover_sector >= 0:
		_draw_hover_tip(gs, planet, view)


func _draw_hover_tip(gs: Control, planet: Planet, view: Rect2) -> void:
	var sec: Sector = planet.get_sector(_hover_sector)
	if sec == null:
		return
	var w: WorldState = session.world
	var lines: PackedStringArray = PackedStringArray()
	if not w.is_sector_known(LOCAL_PLAYER, sec.id):
		# v17: туман — никаких данных о биоме/владельце/населении.
		lines.append("Сектор %d — Неизвестно" % [sec.id + 1])
		lines.append("Не разведан: нужен обзор или разведка")
	else:
		lines.append("Сектор %d — %s" % [sec.id + 1, String(data.biome_entry(sec.biome).get("title", sec.biome))])
		var colony: Colony = w.colony_in_sector(sec.id)
		if colony != null:
			var fid: String = VisualAssets.faction_for_owner(w, colony.owner, faction_id)
			lines.append("%s: %s (население %d)" % [String(data.faction_title(fid)),
				colony.name if colony.name != "" else "поселение", colony.population])
		var summary: Dictionary = sector_summary(w, sec.id)
		lines.append("Колонистов: %d   •   построек: %d (готово %d)" % [int(summary["units"]), int(summary["buildings"]), int(summary["complete"])])
	var font: Font = ThemeDB.fallback_font
	var width: float = 0.0
	for ln: String in lines:
		width = maxf(width, font.get_string_size(ln, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	var box: Rect2 = Rect2(_hover_pos + Vector2(16.0, 12.0), Vector2(width + 18.0, 18.0 * float(lines.size()) + 10.0))
	box.position.x = clampf(box.position.x, 4.0, maxf(4.0, view.size.x - box.size.x - 4.0))
	box.position.y = clampf(box.position.y, 4.0, maxf(4.0, view.size.y - box.size.y - 4.0))
	gs.draw_rect(box, Color(UiTheme.PANEL, 0.94))
	gs.draw_rect(box, UiTheme.PANEL_BORDER, false, 1.0)
	for i: int in range(lines.size()):
		gs.draw_string(font, box.position + Vector2(9.0, 18.0 + 18.0 * float(i)), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTheme.TEXT)


## Этап D: сводка населения и построек сектора для глобальной карты и подсказки.
func sector_summary(world: WorldState, sector_id: int) -> Dictionary:
	var units: Array[Unit] = world.units_in_sector(sector_id)
	var colony: Colony = world.colony_in_sector(sector_id)
	var total: int = 0
	var complete: int = 0
	if colony != null:
		for b: Building in colony.buildings:
			if b == null:
				continue
			total += 1
			if b.complete:
				complete += 1
	return {"units": units.size(), "buildings": total, "complete": complete, "colony": colony != null}


## Этап D: компактные пиктограммы состава гекса под маркером поселения.
## Точки — колонисты (цвет фракции владельца), квадраты — постройки (янтарные готовые, серые стройки).
func _draw_sector_occupants(gs: Control, center: Vector2, sec: Sector, w: WorldState, colony: Colony) -> void:
	var units: Array[Unit] = w.units_in_sector(sec.id)
	var built: int = 0
	var sites: int = 0
	if colony != null:
		for b: Building in colony.buildings:
			if b == null:
				continue
			if b.complete:
				built += 1
			else:
				sites += 1
	if units.is_empty() and built == 0 and sites == 0:
		return
	var shown_u: int = mini(units.size(), 8)
	var shown_b: int = mini(built, 8)
	var shown_s: int = mini(sites, maxi(0, 8 - shown_b))
	var extra: int = maxi(0, units.size() - shown_u) + maxi(0, built + sites - shown_b - shown_s)
	var dot_w: float = 9.0
	var sq_w: float = 11.0
	var width: float = 12.0 + float(shown_u) * dot_w + float(shown_b + shown_s) * sq_w
	if extra > 0:
		width += 22.0
	var y: float = center.y + 15.0
	var rect: Rect2 = Rect2(center.x - width * 0.5, y, width, 18.0)
	gs.draw_rect(rect, Color(UiTheme.INK, 0.78))
	gs.draw_rect(rect, Color(UiTheme.PANEL_BORDER, 0.7), false, 1.0)
	var cursor: float = rect.position.x + 7.0
	for i: int in range(shown_u):
		var u: Unit = units[i]
		var fid: String = VisualAssets.faction_for_owner(w, u.owner, faction_id)
		gs.draw_circle(Vector2(cursor + 2.5, y + 9.0), 3.4, data.faction_color(fid))
		gs.draw_arc(Vector2(cursor + 2.5, y + 9.0), 3.4, 0.0, TAU, 12, Color(1, 1, 1, 0.55), 1.0, true)
		cursor += dot_w
	for j: int in range(shown_b):
		gs.draw_rect(Rect2(cursor + 1.0, y + 5.5, 6.5, 7.0), Color("#e3c37a"))
		cursor += sq_w
	for k: int in range(shown_s):
		gs.draw_rect(Rect2(cursor + 1.0, y + 5.5, 6.5, 7.0), Color("#b6a98d"))
		cursor += sq_w
	if extra > 0:
		gs.draw_string(ThemeDB.fallback_font, Vector2(cursor - 1.0, y + 13.0), "+%d" % extra, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, UiTheme.TEXT)
	# Этап D: «живые» маркеры движения внутри гекса. Карта перерисовывается каждый кадр,
	# а точка следует за дробным Unit.render_pos (сглаженным движением симуляции).
	var sector_ref: Sector = w.get_sector(sec.id)
	if sector_ref != null:
		for u: Unit in units:
			var p: Vector2 = map_unit_point(center, sector_ref, u, _hex_radius())
			var fcol: Color = data.faction_color(VisualAssets.faction_for_owner(w, u.owner, faction_id))
			gs.draw_circle(p, 5.2, Color(UiTheme.INK, 0.9))
			gs.draw_circle(p, 4.0, fcol)
			gs.draw_arc(p, 4.0, 0.0, TAU, 14, Color(1, 1, 1, 0.85), 1.2, true)
			if w.units.size() <= 12 or u.owner == LOCAL_PLAYER:
				gs.draw_string(ThemeDB.fallback_font, p + Vector2(-4.0, -7.0), str(u.id), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.8))


## Этап D: позиция движущегося маркера колониста на глобальном гексе.
## render_pos — дробные координаты клетки внутри сектора; масштабируем их в эллипс гекса.
func map_unit_point(center: Vector2, sec: Sector, u: Unit, s: float) -> Vector2:
	var max_x: float = float(maxi(1, sec.width - 1))
	var max_y: float = float(maxi(1, sec.height - 1))
	var rp: Vector2 = u.render_pos
	if rp == Vector2.ZERO and u.cell != Vector2i.ZERO:
		rp = Vector2(u.cell.x, u.cell.y)
	var nx: float = clampf(rp.x / max_x, 0.0, 1.0) * 2.0 - 1.0
	var ny: float = clampf(rp.y / max_y, 0.0, 1.0) * 2.0 - 1.0
	return center + Vector2(nx * s * 0.48, s * 0.08 + ny * s * 0.34)


# ---------------------------------------------------------------- Ввод

## Клавиатура карты: Enter — войти в поселение выбранного сектора, Esc — закрыть
## меню действий или открыть меню игры, Tab — переключить вид (сектор), Space / = / − —
## темп игры (раньше карта слушала только Esc и Enter, поэтому хоткеи «не работали»).
func _unhandled_input(event: InputEvent) -> void:
	if session == null or not is_visible_in_tree():
		return
	if view_host != null and view_host.has_method("is_game_menu_open") and view_host.is_game_menu_open():
		return
	if not (event is InputEventKey):
		return
	var key: InputEventKey = event as InputEventKey
	if not key.pressed or key.echo:
		return
	var code: int = int(key.keycode)
	if code == _key_for("menu"):
		# Порядок Esc: меню ПКМ -> меню игры.
		if _menu != null:
			close_menu()
			_mark_handled()
			return
		if view_host != null and view_host.has_method("open_game_menu"):
			view_host.open_game_menu()
			_mark_handled()
			return
		if _escape_to_colony():
			_mark_handled()
		return
	if code == _key_for("toggle_view"):
		if view_host != null and view_host.has_method("toggle_view"):
			view_host.toggle_view()
			_mark_handled()
		return
	if code == _key_for("pause"):
		_press_pause()
		_mark_handled()
		return
	if code == _key_for("speed_up"):
		_press_faster()
		_mark_handled()
		return
	if code == _key_for("speed_down"):
		_press_slower()
		_mark_handled()
		return
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		_on_enter_pressed()
		_mark_handled()


## Код клавиши действия из настроек (по умолчанию — GameSettings.DEFAULT_KEYS).
func _key_for(action: String) -> int:
	if settings != null:
		return settings.key_for(action)
	return GameSettings.default_key(action)


## Темп игры — в ту же панель времени, что и в поселении (одна точка управления).
func _press_pause() -> void:
	if _time_panel != null:
		_time_panel.press_pause()
	elif session != null:
		session.command_toggle_pause(LOCAL_PLAYER)


func _press_faster() -> void:
	if _time_panel != null:
		_time_panel.press_faster()
	elif session != null:
		session.command_speed_up(LOCAL_PLAYER)


func _press_slower() -> void:
	if _time_panel != null:
		_time_panel.press_slower()
	elif session != null:
		session.command_speed_down(LOCAL_PLAYER)


## Esc на карте: переход в поселение выбранного своего сектора. Если нельзя —
## короткая подсказка с причиной (мир и вид не меняются).
func _escape_to_colony() -> bool:
	var sid: int = _selected_sector if _selected_sector >= 0 else _back_sector
	if view_host != null and view_host.has_method("show_colony"):
		var reason: String = ""
		if view_host.has_method("colony_enter_reason"):
			reason = String(view_host.colony_enter_reason(sid))
		if reason != "":
			notice(reason)
			return true
		view_host.show_colony(sid)
		return true
	back_requested.emit()
	return true


## Отметить событие обработанным: оба вида живут рядом, и без этой отметки
## тот же Esc получил бы и скрытый вид (и тут же вернул бы всё обратно).
func _mark_handled() -> void:
	if is_inside_tree() and get_viewport() != null:
		get_viewport().set_input_as_handled()


func _on_map_input(event: InputEvent) -> void:
	if session == null:
		return
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_zoom = clampf(_zoom * ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			_canvas.queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_zoom = clampf(_zoom / ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			_canvas.queue_redraw()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press_pos = mb.position
				_dragging = false
			else:
				var sid: int = _sector_at(mb.position)
				if sid >= 0 and not _dragging:
					_left_click(sid)
				_dragging = false
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			_dragging = mb.pressed
			return
		if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			var sid2: int = _sector_at(mb.position)
			if sid2 >= 0:
				open_context_menu(sid2, mb.position)
			else:
				close_menu()
			return
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_hover_pos = mm.position
		_hover_sector = _sector_at(mm.position)
		if _dragging:
			_cam_pan += mm.relative
			_clamp_pan()
		elif (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0 and _press_pos.distance_to(mm.position) > 6.0:
			_dragging = true
		_canvas.queue_redraw()


func _left_click(sid: int) -> void:
	close_menu()
	# Этап E: если в поселении выбраны колонисты, обычный клик по гексу карты —
	# приказ автоматического путешествия в этот сектор (TRAVEL через порты).
	if selection != null and not selection.is_empty() and sid != _back_sector:
		var travelers: Array[int] = []
		for uid: int in selection.selected:
			var u: Unit = session.world.units.get(uid, null) as Unit
			if u != null and u.is_colonist() and u.owner == LOCAL_PLAYER:
				travelers.append(uid)
		if not travelers.is_empty():
			session.commands.enqueue(Command.make_travel(LOCAL_PLAYER, travelers, sid))
			notice_info("Отряд отправлен в сектор %d автоматическим маршрутом" % (sid + 1))
			return
	select_sector(sid)
	var is_double: bool = sid == _last_click_sector and (_now - _last_click_time) <= 0.4
	_last_click_sector = sid
	_last_click_time = _now
	if is_double:
		enter_sector(sid)


## Войти в поселение сектора (вид): переключение без загрузки через хост.
func enter_sector(sector_id: int) -> bool:
	var w: WorldState = session.world
	if w.colony_in_sector(sector_id) == null:
		return false
	enter_colony_requested.emit(sector_id)
	if view_host != null and view_host.has_method("show_colony"):
		view_host.show_colony(sector_id)
		return true
	return false


func _on_enter_pressed() -> void:
	if _selected_sector < 0:
		return
	if not enter_sector(_selected_sector):
		var reason: String = ""
		if view_host != null and view_host.has_method("colony_enter_reason"):
			reason = String(view_host.colony_enter_reason(_selected_sector))
		if reason == "":
			reason = "в секторе %d нет своего поселения" % (_selected_sector + 1)
		notice(reason)
		return
	_update_hud()


# ---------------------------------------------------------------- Меню ПКМ (только query_actions)

## Открыть меню действий сектора: пункты — строго из query_actions(player, sector).
func open_context_menu(sector_id: int, at: Vector2) -> void:
	close_menu()
	if session == null:
		return
	_menu_sector = sector_id
	select_sector(sector_id)
	_menu = PanelContainer.new()
	_menu.custom_minimum_size = Vector2(268, 0)
	add_child(_menu)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 4)
	_menu.add_child(_menu_box)

	var w: WorldState = session.world
	var sec: Sector = w.get_sector(sector_id)
	var head: Label = UiTheme.label("Сектор %d — %s" % [sector_id + 1,
		String(data.biome_entry(sec.biome).get("title", sec.biome)) if sec != null else ""], 14, UiTheme.ACCENT)
	_menu_box.add_child(head)

	_menu_items = session.commands.query_actions(LOCAL_PLAYER, sector_id)
	_rebuild_menu_items()

	var vp: Vector2 = size if size.x > 0.0 else Vector2(1280, 720)
	_menu.position = Vector2(clampf(at.x, 8.0, maxf(8.0, vp.x - 276.0)), clampf(at.y, float(HUD_HEIGHT) + 4.0, maxf(float(HUD_HEIGHT) + 4.0, vp.y - 60.0)))


## Пересобрать кнопки меню по _menu_items (актуальный список query_actions).
func _rebuild_menu_items() -> void:
	if _menu_box == null:
		return
	for ch: Node in _menu_box.get_children():
		if ch is Button:
			_menu_box.remove_child(ch)
			ch.queue_free()
	for item: Dictionary in _menu_items:
		var action: String = String(item.get("action", ""))
		var enabled: bool = bool(item.get("enabled", false))
		var reason: String = String(item.get("reason", ""))
		var title: String = String(ACTION_TITLES.get(action, action))
		var cost: Dictionary = item.get("cost", {}) as Dictionary
		if enabled and not cost.is_empty():
			var parts: PackedStringArray = PackedStringArray()
			for k: Variant in cost.keys():
				parts.append("%s %.0f" % [String(data.resource_entry(String(k)).get("title", String(k))), float(cost[k])])
			title += " (%s)" % ", ".join(parts)
		var b: Button = Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(252, 32)
		b.disabled = not enabled
		b.text = title if enabled else "%s — %s" % [title, String(REASON_TITLES.get(reason, reason))]
		b.tooltip_text = "" if enabled else reason
		b.set_meta("action", action)
		b.set_meta("enabled", enabled)
		b.set_meta("reason", reason)
		var act_now: String = action
		b.pressed.connect(func() -> void: _on_menu_action(act_now))
		_menu_box.add_child(b)
	# Подтверждение разрушения: если выбран пункт с needs_confirm — кнопка «Подтвердить».
	if _menu_confirm_action != "":
		var ok_btn: Button = UiTheme.button("Подтвердить: " + String(ACTION_TITLES.get(_menu_confirm_action, _menu_confirm_action)), 34)
		ok_btn.focus_mode = Control.FOCUS_NONE
		ok_btn.pressed.connect(func() -> void: _confirm_action())
		_menu_box.add_child(ok_btn)
	var cancel: Button = Button.new()
	cancel.text = "Отмена"
	cancel.focus_mode = Control.FOCUS_NONE
	cancel.custom_minimum_size = Vector2(252, 28)
	cancel.pressed.connect(close_menu)
	_menu_box.add_child(cancel)


## Нажатие пункта меню: только отправка команды (или переход/переименование-ввод).
func _on_menu_action(action: String) -> void:
	if session == null or _menu_sector < 0:
		return
	var item: Dictionary = {}
	for it: Dictionary in _menu_items:
		if String(it.get("action", "")) == action:
			item = it
			break
	if item.is_empty() or not bool(item.get("enabled", false)):
		return
	if action == "enter_colony":
		enter_sector(_menu_sector)
		close_menu()
		return
	if action == Command.RENAME_SETTLEMENT:
		_open_rename(int(item.get("colony_id", 0)))
		return
	if bool(item.get("needs_confirm", false)) and _menu_confirm_action != action:
		_menu_confirm_action = action
		_rebuild_menu_items()
		return
	_enqueue_action(action, item)
	close_menu()


func _confirm_action() -> void:
	var action: String = _menu_confirm_action
	_menu_confirm_action = ""
	if action == "":
		return
	for it: Dictionary in _menu_items:
		if String(it.get("action", "")) == action:
			_enqueue_action(action, it)
			break
	close_menu()


## Отправить команду выбранного действия (единственный путь изменения мира).
func _enqueue_action(action: String, item: Dictionary) -> void:
	var cmds: CommandProcessor = session.commands
	var colony_id: int = int(item.get("colony_id", 0))
	match action:
		Command.FOUND_SETTLEMENT:
			cmds.enqueue(Command.make_found_settlement(LOCAL_PLAYER, _menu_sector))
		Command.EXPLORE:
			cmds.enqueue(Command.make_explore(LOCAL_PLAYER, _menu_sector))
		Command.DESTROY_SETTLEMENT:
			cmds.enqueue(Command.make_destroy_settlement(LOCAL_PLAYER, colony_id))
		Command.LOOT_SETTLEMENT:
			cmds.enqueue(Command.make_loot_settlement(LOCAL_PLAYER, colony_id))
		Command.SEND_RESOURCES:
			cmds.enqueue(Command.make_send_resources(LOCAL_PLAYER, colony_id, colony_id, {}))
		Command.SET_ALLIANCE:
			cmds.enqueue(Command.make_set_alliance(LOCAL_PLAYER, 2))
		Command.INVADE_SETTLEMENT:
			var ids: Array[int] = selection.selected.duplicate()
			cmds.enqueue(Command.make_invade_settlement(LOCAL_PLAYER, colony_id, ids))
		Command.TRAVEL:
			var travelers: Array[int] = selection.selected.duplicate()
			cmds.enqueue(Command.make_travel(LOCAL_PLAYER, travelers, _menu_sector))
		_:
			return


## Ввод нового имени поселения (ренейм — только отображаемое имя, не state_hash).
func _open_rename(colony_id: int) -> void:
	if colony_id <= 0:
		return
	_rename_colony = colony_id
	_rename_edit = LineEdit.new()
	var c: Colony = session.world.get_colony(colony_id)
	_rename_edit.text = c.name if c != null else ""
	_rename_edit.max_length = int(data.settlement_cfg("rename").get("max_length", 28))
	_rename_edit.custom_minimum_size = Vector2(252, 30)
	_rename_edit.text_submitted.connect(func(_t: String) -> void: _apply_rename())
	# Esc внутри поля имени — отмена переименования (поле в фокусе съедает Esc само).
	_rename_edit.gui_input.connect(_on_rename_input)
	_menu_box.add_child(_rename_edit)
	var ok: Button = UiTheme.button("Сохранить имя", 32)
	ok.focus_mode = Control.FOCUS_NONE
	ok.pressed.connect(_apply_rename)
	_menu_box.add_child(ok)
	_rename_edit.grab_focus()


func _on_rename_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and int((event as InputEventKey).keycode) == KEY_ESCAPE:
		var edit: LineEdit = _rename_edit
		if edit != null:
			edit.accept_event()
		close_menu()
		if edit != null:
			edit.release_focus()


func _apply_rename() -> void:
	if _rename_edit == null or session == null or _rename_colony <= 0:
		return
	var new_name: String = _rename_edit.text.strip_edges()
	if new_name != "":
		session.commands.enqueue(Command.make_rename_settlement(LOCAL_PLAYER, _rename_colony, new_name))
	_rename_edit = null
	_rename_colony = 0
	close_menu()


func close_menu() -> void:
	_menu_confirm_action = ""
	if _rename_edit != null and _rename_edit.has_focus():
		_rename_edit.release_focus()
	_rename_edit = null
	_rename_colony = 0
	if _menu != null:
		_menu.queue_free()
		_menu = null
		_menu_box = null
	_menu_sector = -1
	_menu_items = []


## Для тестов/отладки: текущие пункты меню [{"action", "enabled", "reason"}].
func menu_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for it: Dictionary in _menu_items:
		out.append({"action": String(it.get("action", "")), "enabled": bool(it.get("enabled", false)),
			"reason": String(it.get("reason", ""))})
	return out
