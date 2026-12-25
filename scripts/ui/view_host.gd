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


## Показать вид колонии (двойной клик по сектору / Esc с карты / кнопка «В поселение»).
func show_colony(sector_id: int = -1) -> void:
	if session == null or map_view == null or colony_view == null:
		return
	var sid: int = sector_id
	if sid < 0:
		sid = colony_view.sector_id
	var w: WorldState = session.world
	if w != null and w.colony_in_sector(sid) == null and w.planet != null:
		sid = w.planet.capital_sector_id
	if sid >= 0 and sid != colony_view.sector_id:
		colony_view.sector_id = sid
		colony_view.selection.clear()
	_showing_map = false
	map_view.visible = false
	colony_view.visible = true


func toggle_view() -> void:
	if _showing_map:
		show_colony(_back_sector)
	else:
		show_map()


func is_map_visible() -> bool:
	return _showing_map
