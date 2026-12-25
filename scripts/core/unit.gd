class_name Unit
extends RefCounted
## Юнит (этап 2: колонисты, навыки, приказы добычи/стройки/патруля; бой — этап 3).

const ORDER_NONE: String = ""
const ORDER_GATHER: String = "gather"
const ORDER_BUILD: String = "build"
## Этап 4: приказы движения. MOVE — идти и не вступать в бой; ATTACK_MOVE — идти
## и атаковать встреченных врагов (бой подключается на этапе 3); HOLD — стоять и не преследовать.
const ORDER_MOVE: String = "move"
const ORDER_ATTACK_MOVE: String = "attack_move"
const ORDER_HOLD: String = "hold"

var id: int = 0
var owner: int = 1
var sector_id: int = 0
## Тип юнита: "" — обычный юнит, "settler" — колонист (данные в colonists.json).
var type_id: String = ""
## Колония, к которой приписан колонист (0 — нет).
var colony_id: int = 0
## Текущая клетка (целочисленная, для логики и поиска пути).
var cell: Vector2i = Vector2i.ZERO
## Путь, по которому идёт юнит: список клеток БЕЗ текущей позиции.
var path: Array[Vector2i] = []
## Прогресс перехода к следующей клетке пути (0..1).
var move_progress: float = 0.0
## Скорость в клетках в секунду.
var speed: float = 2.0
## Плавная позиция в координатах клеток сектора (для отрисовки).
var render_pos: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0

## Навыки: skill_id -> уровень (1..max_level).
var skills: Dictionary = {}
## Опыт навыков: skill_id -> накопленный опыт до следующего уровня.
var skill_xp: Dictionary = {}

## Текущий рабочий приказ: ORDER_NONE / ORDER_GATHER / ORDER_BUILD.
var order_kind: String = ORDER_NONE
## Клетка, к которой относится приказ (точка ресурса или стройплощадка).
var order_cell: Vector2i = Vector2i(-1, -1)
## Задача на работу (WorkTask.id), если order_kind == ORDER_BUILD.
var order_task_id: int = 0

## Патруль: точки по кругу (пусто — патруля нет).
var patrol_points: Array[Vector2i] = []
## Индекс точки, к которой юнит сейчас идёт.
var patrol_index: int = 0

## Очередь отложенных приказов (клавиша Shift): [{"kind": String, "x": int, "y": int}, ...].
## Приказ из очереди берётся, когда юнит закончил движение по текущему приказу.
var order_queue: Array[Dictionary] = []


func is_moving() -> bool:
	return not path.is_empty()


## Свободен ли юнит: никуда не идёт, не занят работой, не патрулирует и не имеет
## отложенных приказов (для клавиши F1 — выбор бездействующего рабочего).
func is_idle() -> bool:
	return not is_moving() and order_kind == ORDER_NONE and patrol_points.is_empty() and order_queue.is_empty()


## Приказы движения (не работа): по окончании пути можно взять следующий из очереди.
func is_move_order() -> bool:
	return order_kind == ORDER_MOVE or order_kind == ORDER_ATTACK_MOVE


func next_cell() -> Vector2i:
	if path.is_empty():
		return cell
	return path[0]


func is_colonist() -> bool:
	return type_id != ""


func skill_level(skill_id: String) -> int:
	return int(skills.get(skill_id, 0))


func skill_xp_of(skill_id: String) -> float:
	return float(skill_xp.get(skill_id, 0.0))


## Добавить опыт навыка. Возвращает true, если навык вырос.
## Порог следующего уровня: xp_per_level * текущий уровень (растёт с уровнем).
func add_skill_xp(skill_id: String, amount: float, data: GameData) -> bool:
	if amount <= 0.0:
		return false
	var level: int = skill_level(skill_id)
	if level <= 0:
		return false
	var max_level: int = data.skill_max_level(skill_id)
	if level >= max_level:
		return false
	var xp: float = skill_xp_of(skill_id) + amount
	var need: float = data.skill_xp_per_level(skill_id) * float(level)
	var leveled: bool = false
	while xp >= need and level < max_level:
		xp -= need
		level += 1
		need = data.skill_xp_per_level(skill_id) * float(level)
		leveled = true
	skill_xp[skill_id] = xp
	skills[skill_id] = level
	return leveled


func clear_work_order() -> void:
	order_kind = ORDER_NONE
	order_cell = Vector2i(-1, -1)
	order_task_id = 0


func clear_orders() -> void:
	path.clear()
	move_progress = 0.0
	render_pos = Vector2(cell.x, cell.y)
	clear_work_order()
	patrol_points.clear()
	patrol_index = 0
	order_queue.clear()
