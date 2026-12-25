class_name ViewHost
extends Control
## Хост двух видов: колония (GameScreen) и карта планеты (GlobalMapScreen).
## Оба экрана создаются один раз и живут всё время игры; переключение — только
## видимостью (без загрузки сцен и без пересоздания GameSession).
## Общая модель выделения и камера каждого вида сохраняются между переключениями.
## Логика мира не здесь: виды только читают WorldState и шлют команды через CommandProcessor.

signal menu_requested

var session: GameSession = null
var data: GameData = null
var faction_id: String = "human"
var selection: SelectionModel = null

var colony_view: GameScreen = null
var map_view: GlobalMapScreen = null

var _showing_map: bool = false
var _back_sector: int = -1


func setup(p_session: GameSession, p_faction: String = "human", p_selection: SelectionModel = null) -> void:
	session = p_session
	data = session.data if session != null else null
	faction_id = p_faction if p_faction != "" else "human"
	selection = p_selection if p_selection != null else SelectionModel.new()


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if session == null or colony_view != null:
		return

	colony_view = GameScreen.new()
	colony_view.setup(session, faction_id)
	colony_view.selection = selection
	colony_view.view_host = self
	colony_view.menu_requested.connect(_on_colony_menu)
	add_child(colony_view)

	map_view = GlobalMapScreen.new()
	map_view.setup(session, faction_id, selection)
	map_view.view_host = self
	map_view.enter_colony_requested.connect(show_colony)
	add_child(map_view)

	_back_sector = colony_view.sector_id
	map_view._back_sector = _back_sector
	map_view.visible = false


func _on_colony_menu() -> void:
	menu_requested.emit()


## Показать карту планеты (Enter / Esc из вида колонии).
func show_map() -> void:
	if session == null or map_view == null or colony_view == null:
		return
	_back_sector = colony_view.sector_id
	map_view._back_sector = _back_sector
	map_view.select_sector(colony_view.sector_id)
	_showing_map = true
	colony_view.visible = false
	map_view.visible = true


## Причина, по которой нельзя войти в поселение сектора ("" — можно войти).
## Ui показывает её короткой подсказкой вместо тихого перехода в другой сектор.
func colony_enter_reason(sector_id: int) -> String:
	if session == null or session.world == null:
		return "мир ещё не создан"
	var w: WorldState = session.world
	if sector_id < 0:
		return "сектор не выбран"
	if w.get_sector(sector_id) == null:
		return "сектора %d не существует" % (sector_id + 1)
	var colony: Colony = w.colony_in_sector(sector_id)
	if colony == null:
		return "в секторе %d нет поселения" % (sector_id + 1)
	if colony.owner != 1:
		return "поселение сектора %d не ваше" % (sector_id + 1)
	return ""


## Показать вид колонии (двойной клик по сектору / Esc с карты / кнопка «В поселение»).
## Возвращает true, если переход состоялся (в сектор с поселением).
func show_colony(sector_id: int = -1) -> bool:
	if session == null or map_view == null or colony_view == null:
		return false
	var sid: int = sector_id
	if sid < 0:
		sid = colony_view.sector_id
	var w: WorldState = session.world
	# Молчаливой подмены сектора нет: без поселения — не переходим (причину
	# показывает colony_enter_reason). Исключение — сам вызов без аргумента из UX.
	if w != null and w.colony_in_sector(sid) == null:
		if sector_id >= 0:
			return false
		sid = colony_view.sector_id
	if sid >= 0 and sid != colony_view.sector_id:
		colony_view.sector_id = sid
		colony_view.selection.clear()
	_showing_map = false
	map_view.visible = false
	colony_view.visible = true
	return true


func toggle_view() -> void:
	if _showing_map:
		show_colony(_back_sector)
	else:
		show_map()


func is_map_visible() -> bool:
	return _showing_map
