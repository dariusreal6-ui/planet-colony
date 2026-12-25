class_name Unit
extends RefCounted
## Юнит (колонист или боевой юнит). Один и тот же объект: воин, исследователь,
## строитель — это колонисты с разными навыками и экипировкой. Отдельных классов ролей нет.
## Этап 5: сытость (satiety), экипировка (weapon/armour/tool/headwear), m(S),
## единая функция характеристик stats().

const ORDER_NONE: String = ""
const ORDER_GATHER: String = "gather"
const ORDER_BUILD: String = "build"
const ORDER_MOVE: String = "move"
const ORDER_ATTACK_MOVE: String = "attack_move"
const ORDER_HOLD: String = "hold"
## Этап 5: приказы работы/потребностей/обучения/производства.
const ORDER_EAT: String = "eat"
const ORDER_TEACH: String = "teach"
const ORDER_PRODUCE: String = "produce"
const ORDER_ODD_JOB: String = "odd_job"
## Этап 5: атака конкретной цели (команда ATTACK; бой — минимальный, см. CombatSystem).
const ORDER_ATTACK: String = "attack"

## Миграция навыков этапа 5: старые id -> новые (набор из 12 навыков skills.json).
const SKILL_MIGRATION: Dictionary = {"gather": "mining", "build": "construction"}
## Слоты экипировки (items.json -> slot).
const EQUIP_SLOTS: Array[String] = ["weapon", "armour", "tool", "headwear"]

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

## Сытость S в [0, 1] (этап 5). 1.0 — сыт, 0 — голоден (теряет здоровье).
var satiety: float = 1.0
## Экипировка: слот -> item_id ("" — пусто). Слоты: weapon, armour, tool, headwear.
var equipment: Dictionary = {"weapon": "", "armour": "", "tool": "", "headwear": ""}
## В бою ли юнит в этом тике (выставляет CombatSystem). В бою экипировку не меняют.
var in_combat: bool = false

## Навыки: skill_id -> уровень (0..max_level).
var skills: Dictionary = {}
## Опыт навыков: skill_id -> накопленный опыт до следующего уровня.
var skill_xp: Dictionary = {}

## Текущий рабочий приказ: ORDER_NONE / ORDER_GATHER / ORDER_BUILD / ORDER_PRODUCE ...
var order_kind: String = ORDER_NONE
## Клетка, к которой относится приказ (точка ресурса, стройплощадка, здание).
var order_cell: Vector2i = Vector2i(-1, -1)
## Задача на работу (WorkTask.id) для ORDER_BUILD; id здания для ORDER_PRODUCE;
## id ученика для ORDER_TEACH.
var order_task_id: int = 0
## Ключ разового задания (ORDER_ODD_JOB -> needs.json odd_jobs) и навык обучения.
var order_job: String = ""
var order_skill: String = ""
## Что делать после того, как голодный колонист поест (восстановление приказа).
var eat_resume: Dictionary = {}

## Патруль: точки по кругу (пусто — патруля нет).
var patrol_points: Array[Vector2i] = []
## Индекс точки, к которой юнит сейчас идёт.
var patrol_index: int = 0

## Очередь отложенных приказов (клавиша Shift): [{"kind": String, "x": int, "y": int}, ...].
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


func is_dead() -> bool:
	return hp <= 0.0


func skill_level(skill_id: String) -> int:
	return int(skills.get(skill_id, 0))


func skill_xp_of(skill_id: String) -> float:
	return float(skill_xp.get(skill_id, 0.0))


## Добавить опыт навыка. Возвращает true, если навык вырос.
## Порог перехода на следующий уровень: data.skill_xp_to_next(skill, level) —
## xp_base * xp_growth^level («опыт до уровня L = 100 * 1.6^(L-1)»), max_level = 10.
## Уровень 0 тоже растёт (нужно для TEACH и разовых заданий, этап 5).
func add_skill_xp(skill_id: String, amount: float, data: GameData) -> bool:
	if amount <= 0.0:
		return false
	var max_level: int = data.skill_max_level(skill_id)
	var level: int = clampi(skill_level(skill_id), 0, max_level)
	if level >= max_level:
		return false
	var xp: float = skill_xp_of(skill_id) + amount
	var need: float = data.skill_xp_to_next(skill_id, level)
	var leveled: bool = false
	while xp >= need and level < max_level:
		xp -= need
		level += 1
		need = data.skill_xp_to_next(skill_id, level)
		leveled = true
	skill_xp[skill_id] = xp if level < max_level else 0.0
	skills[skill_id] = level
	return leveled


# ---------------------------------------------------------------- Этап 5: сытость, экипировка, характеристики

## ЕДИНСТВЕННАЯ функция множителя m(S): применяется и к работе, и к урону.
## S >= threshold -> 1.0; ниже — линейно от min_multiplier (S=0) до 1.0 (S=threshold).
static func satiety_multiplier(s: float, data: GameData) -> float:
	var w: Dictionary = data.needs_cfg("work")
	var threshold: float = float(w.get("threshold", 0.6))
	var min_mult: float = float(w.get("min_multiplier", 0.4))
	if threshold <= 0.0:
		return 1.0
	return lerpf(min_mult, 1.0, clampf(s / threshold, 0.0, 1.0))


## m(S) для юнита (работа и урон идут через одну и ту же функцию satiety_multiplier).
func work_multiplier(data: GameData) -> float:
	return satiety_multiplier(satiety, data)


func combat_multiplier(data: GameData) -> float:
	return satiety_multiplier(satiety, data)


func item_in_slot(slot: String) -> String:
	return String(equipment.get(slot, ""))


## ЕДИНСТВЕННАЯ функция характеристик: база + навыки + предметы + m(S).
## Возвращает {"damage", "armor", "work_speed", "m"}.
func stats(data: GameData) -> Dictionary:
	var combat: Dictionary = data.combat_cfg()
	var damage: float = float(combat.get("base_damage", 2.0))
	var armor: float = float(combat.get("base_armor", 0.0))
	var work_speed: float = 1.0
	var damage_skill: String = "melee"
	for slot: String in EQUIP_SLOTS:
		var item_id: String = item_in_slot(slot)
		if item_id == "":
			continue
		var entry: Dictionary = data.item_entry(item_id)
		if entry.is_empty():
			continue
		var mods: Dictionary = entry.get("modifiers", {}) as Dictionary
		damage += float(mods.get("damage", 0.0))
		armor += float(mods.get("armor", 0.0))
		work_speed += float(mods.get("work_speed", 0.0))
		var ds: String = String(entry.get("damage_skill", ""))
		if ds != "":
			damage_skill = ds
	# Навык боя (melee/shooting) из данных навыка: rate_per_level * уровень.
	damage += data.skill_rate_per_level(damage_skill) * float(skill_level(damage_skill))
	var m: float = combat_multiplier(data)
	return {
		"damage": maxf(damage, 0.0) * m,
		"armor": maxf(armor, 0.0),
		"work_speed": maxf(work_speed, 0.0) * m,
		"m": m,
	}


# ---------------------------------------------------------------- Миграция навыков (этап 5)

## Старый id навыка -> новый (gather -> mining, build -> construction).
static func migrate_skill_id(skill_id: String) -> String:
	return String(SKILL_MIGRATION.get(skill_id, skill_id))


## Переименовать навыки и опыт по таблице миграции, значения сохранить.
func migrate_skills() -> void:
	var new_levels: Dictionary = {}
	for key: Variant in skills.keys():
		new_levels[migrate_skill_id(String(key))] = skills[key]
	var new_xp: Dictionary = {}
	for key: Variant in skill_xp.keys():
		new_xp[migrate_skill_id(String(key))] = skill_xp[key]
	skills = new_levels
	skill_xp = new_xp


func equipped_items() -> Array[String]:
	var out: Array[String] = []
	for slot: String in EQUIP_SLOTS:
		var item_id: String = item_in_slot(slot)
		if item_id != "":
			out.append(item_id)
	return out


func clear_work_order() -> void:
	order_kind = ORDER_NONE
	order_cell = Vector2i(-1, -1)
	order_task_id = 0
	order_job = ""
	order_skill = ""


func clear_orders() -> void:
	path.clear()
	move_progress = 0.0
	render_pos = Vector2(cell.x, cell.y)
	clear_work_order()
	patrol_points.clear()
	patrol_index = 0
	order_queue.clear()
	eat_resume = {}
