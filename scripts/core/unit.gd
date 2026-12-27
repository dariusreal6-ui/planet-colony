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
## Этап B: поведение по расписанию — сон и отдых в своей колонии.
const ORDER_SLEEP: String = "sleep"
const ORDER_REST: String = "rest"
## Этап E: многошаговый переход в целевой сектор по графу соседних гексов.
const ORDER_TRAVEL: String = "travel"
## Этап R: работа шахтёра внутри рудника.
const ORDER_MINE: String = "mine"
## Этап R: шахтёр несёт полный груз руды на склад колонии.
const ORDER_HAUL: String = "haul"
## Носильщик склада: order_cell = клетка здания-получателя, order_job = id ресурса;
## пока carry_amount == 0 — идёт на склад за грузом, иначе несёт его в storage здания.
const ORDER_CARRY: String = "carry"
## Наполнение мира: сбор ягод с переноской в руках, охота на зайца и переноска добычи.
const ORDER_FORAGE_HAUL: String = "forage_haul"
const ORDER_HUNT: String = "hunt"
const ORDER_HUNT_HAUL: String = "hunt_haul"

## Миграция навыков этапа 5: старые id -> новые (набор из 12 навыков skills.json).
const SKILL_MIGRATION: Dictionary = {"gather": "mining", "build": "construction"}
## Слоты экипировки (items.json -> slot). footwear — обувь (рабочие сапоги).
const EQUIP_SLOTS: Array[String] = ["weapon", "armour", "tool", "headwear", "footwear"]
## Виды дня для расписания (data/schedule.json day_kinds): будний день и выходной.
const DAY_KIND_WEEKDAY: String = "weekday"
const DAY_KIND_WEEKEND: String = "weekend"
## Блоки расписания (data/schedule.json blocks).
const BLOCK_SLEEP: String = "sleep"
const BLOCK_WORK: String = "work"
const BLOCK_REST: String = "rest"
const BLOCK_FREE: String = "free"

var id: int = 0
var owner: int = 1
var sector_id: int = 0
## v16: отряд, в котором состоит юнит (0 — без отряда). Ссылка двусторонняя:
## WorldState.squads[squad_id].member_ids содержит этот id.
var squad_id: int = 0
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
## Этап 3: сколько тиков подряд юнит ждёт занятую следующую клетку.
## После pathfinding.blocked_ticks (config.json) — пытается обойти (перепрокладка пути).
var blocked_ticks: int = 0
## Скорость в клетках в секунду.
var speed: float = 2.0
## Плавная позиция в координатах клеток сектора (для отрисовки).
var render_pos: Vector2 = Vector2.ZERO
var hp: float = 100.0
var max_hp: float = 100.0

## Сытость S в [0, 1] (этап 5). 1.0 — сыт, 0 — голоден (теряет здоровье).
var satiety: float = 1.0
## Радость 1..100 (100 — счастлив, 1 — несчастлив). Обновляется NeedsSystem
## детерминированно от сытости, здоровья и текущего занятия; входит в to_dict/hash.
var joy: float = 50.0
## v17: усталость/долг сна 0..1 (0 — отдохнул, 1 — максимум). Растёт, пока бодрствует
## (особенно без сна в расписании), падает во сне/отдыхе. Входит в to_dict/hash.
var sleep_debt: float = 0.0
## Экипировка: слот -> item_id ("" — пусто). Слоты: weapon, armour, tool, headwear, footwear.
var equipment: Dictionary = {"weapon": "", "armour": "", "tool": "", "headwear": "", "footwear": ""}
## В бою ли юнит в этом тике (выставляет CombatSystem). В бою экипировку не меняют.
var in_combat: bool = false
## v17 (автосбор отряда): сколько тиков подряд юнит стоит без дела в клетке idle_cell.
## Растёт в SquadSystem (конец тика), только когда юнит жив, не в отряде, не движется,
## не в бою, без патруля/очереди и с приказом ORDER_NONE или ORDER_HOLD.
## Сбрасывается при любом движении/приказе/бое/смене клетки/смерти; 50 тиков = 5 с.
## Входит в to_dict/from_dict и state_hash (сейв/сеть).
var idle_ticks: int = 0
## Клетка, в которой набран idle_ticks (смена клетки сбрасывает счётчик).
var idle_cell: Vector2i = Vector2i(-1, -1)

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

# ---------------------------------------------------------------- Колонисты: имя, расписание, приоритеты

## Имя колониста (data/names.json; назначается детерминированно при спавне).
var name: String = ""
## Пол: "male" / "female" (data/names.json -> gender_order).
var gender: String = ""
## Возраст в годах.
var age: int = 0
## Расписание: day_kind ("weekday"/"weekend") -> массив блоков по часам суток (24).
## Часы суток: hour_of_day = (tick % ticks_per_day) / (ticks_per_day / 24), без float-дробей.
var schedule: Dictionary = {}
## Этап D: недельный график. day_index (0..6) -> массив из 24 блоков.
## Пустой словарь — используются шаблоны schedule (будни/выходные). День из weekly_schedule
## переопределяет шаблон и повторяется каждую неделю.
var weekly_schedule: Dictionary = {}
## Приоритеты работ: work_type (data/work_priorities.json) -> int (0 — выключено, 1..max).
var priorities: Dictionary = {}
## Этап B: true — приказ поставлен системой поведения (ScheduleSystem), а не игроком.
## Только такие приказы расписание может снять или заменить при смене блока;
## ручные приказы (движение, атака, стройка, удержание...) оно уважает до их завершения.
var auto_order: bool = false
## Целевой сектор для ORDER_TRAVEL (-1 — не задан).
var travel_target_sector: int = -1
## Конечная клетка в целевом секторе для ORDER_TRAVEL ((-1,-1) — только войти в сектор).
var travel_target_cell: Vector2i = Vector2i(-1, -1)
## Этап R: физический перенос ресурсов. Колонист несёт до carry_capacity одинаковых предметов.
var carry_type: String = ""
var carry_amount: int = 0
var carry_capacity: int = 5
## Мастер новой игры: происхождение, трейты (id из colonist_origins.json), пул очков
## навыков (trait_points = free_points кандидата) и стартовый бонус происхождения.
## У обычных/старых колонистов пусто, все множители = 1.0 (дефолт).
var origin_id: String = ""
var origin_title: String = ""
var traits: Array[String] = []
var trait_points: int = 0
var starting_bonus: Dictionary = {}
## Лесной цикл: дробный прогресс рубки дерева (в единицах дерева). Копится, пока
## колонист с ORDER_GATHER стоит у лесного гекса; при смене приказа сбрасывается.
var chop_progress: float = 0.0
## Лесной цикл: клетка рощи, с которой колонист нёс дерево (ORDER_HAUL с order_task_id == 0).
## После разгрузки нужна, чтобы вернуться к той же роще (особенно для ручного приказа).
var haul_source_cell: Vector2i = Vector2i(-1, -1)
## Охота: пауза до следующего удара (сек), запас шкур «за спиной» (мясо лежит в carry).
## Шкуры переносятся вместе с мясом и выкладываются на склад/в хижину при разгрузке.
var hunt_cooldown: float = 0.0
var hunt_hides_pending: int = 0


func is_moving() -> bool:
	return not path.is_empty()


## Свободен ли юнит: никуда не идёт, не занят работой, не патрулирует и не имеет
## отложенных приказов (для клавиши F1 — выбор бездействующего рабочего).
func is_idle() -> bool:
	return not is_moving() and order_kind == ORDER_NONE and patrol_points.is_empty() and order_queue.is_empty()


## Приказы движения (не работа): по окончании пути можно взять следующий из очереди.
func is_move_order() -> bool:
	return order_kind == ORDER_MOVE or order_kind == ORDER_ATTACK_MOVE or order_kind == ORDER_TRAVEL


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


## ЕДИНСТВЕННАЯ функция характеристик: база + навыки + предметы + трейты + технологии + m(S).
## Возвращает {"damage", "armor", "work_speed", "m", "damage_type", "damage_skill",
##             "resistances": {тип урона: доля 0..1}, "accuracy", "evasion"}.
## damage — урон одного удара (в парном бою к нему добавляется бросок d6, см. CombatSystem);
## accuracy — бонус к броску d20 на попадание; evasion — прибавка к сложности попадания по юниту.
## world — необязательный: если передан, учитываются боевые технологии владельца (owner).
## Старые вызовы stats(data) возвращают те же damage/armor/work_speed/m (экономика не затронута).
func stats(data: GameData, world: WorldState = null) -> Dictionary:
	var combat: Dictionary = data.combat_cfg()
	var damage: float = float(combat.get("base_damage", 2.0))
	var armor: float = float(combat.get("base_armor", 0.0))
	var work_speed: float = 1.0
	var damage_skill: String = "melee"
	var weapon_type: String = ""
	var fallback_type: String = ""
	var resistances: Dictionary = {}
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
		var dt: String = String(entry.get("damage_type", ""))
		if dt != "":
			if slot == "weapon":
				weapon_type = dt
			elif fallback_type == "":
				fallback_type = dt
		var res_raw: Variant = entry.get("resistances", {})
		if res_raw is Dictionary:
			for raw_t: Variant in (res_raw as Dictionary).keys():
				var tkey: String = String(raw_t)
				resistances[tkey] = float(resistances.get(tkey, 0.0)) + float((res_raw as Dictionary)[raw_t])
	# Навык боя (melee/shooting) из данных навыка: rate_per_level * уровень.
	damage += data.skill_rate_per_level(damage_skill) * float(skill_level(damage_skill))
	# Трейты/происхождение: боевые бонусы (не ломают экономические ключи).
	damage *= trait_mult(data, "damage_mult")
	armor += trait_add(data, "armor_add")
	var accuracy: float = float(combat.get("accuracy_base", 4.0)) \
		+ float(combat.get("skill_accuracy_per_level", 0.5)) * float(skill_level(damage_skill)) \
		+ trait_add(data, "accuracy_add")
	var evasion: float = float(combat.get("evasion_base", 0.0)) + trait_add(data, "evasion_add")
	# Технологии владельца: боевые эффекты из data/tech_tree.json (только при переданном мире).
	if world != null:
		var tech: Dictionary = TechnologyEffects.combat_bonuses(world, owner, damage_skill, data)
		damage *= float(tech.get("damage_mult", 1.0))
		armor += float(tech.get("armor_add", 0.0))
		accuracy += float(tech.get("accuracy_add", 0.0))
		evasion += float(tech.get("evasion_add", 0.0))
	# Сопротивления: доли 0..1, сумма по экипировке, ограничены max_resistance.
	var max_res: float = clampf(float(combat.get("max_resistance", 0.85)), 0.0, 1.0)
	for tkey2: Variant in resistances.keys():
		resistances[tkey2] = clampf(float(resistances[tkey2]), 0.0, max_res)
	var damage_type: String = String(combat.get("base_damage_type", "blunt"))
	if weapon_type != "":
		damage_type = weapon_type
	elif fallback_type != "":
		damage_type = fallback_type
	var m: float = combat_multiplier(data)
	return {
		"damage": maxf(damage, 0.0) * m,
		"armor": maxf(armor, 0.0),
		"work_speed": maxf(work_speed, 0.0) * m * trait_work_mult(data) * fatigue_work_mult(data),
		"m": m,
		"damage_type": damage_type,
		"damage_skill": damage_skill,
		"resistances": resistances,
		"accuracy": accuracy,
		"evasion": maxf(evasion, 0.0),
	}


## Трейты/происхождение: множитель (произведение эффектов ключа, default 1.0).
func trait_mult(data: GameData, key: String) -> float:
	if data == null or traits.is_empty():
		return 1.0
	var td: Dictionary = data.colonist_origins.get("traits", {}) as Dictionary
	var total: float = 1.0
	for tid: String in traits:
		var eff: Dictionary = (td.get(tid, {}) as Dictionary).get("effects", {}) as Dictionary
		if eff.has(key):
			total *= float(eff[key])
	return total


## Трейты/происхождение: аддитивный бонус (сумма эффектов ключа, default 0.0).
func trait_add(data: GameData, key: String) -> float:
	if data == null or traits.is_empty():
		return 0.0
	var td: Dictionary = data.colonist_origins.get("traits", {}) as Dictionary
	var total: float = 0.0
	for tid: String in traits:
		var eff: Dictionary = (td.get(tid, {}) as Dictionary).get("effects", {}) as Dictionary
		if eff.has(key):
			total += float(eff[key])
	return total


func trait_work_mult(data: GameData) -> float:
	return trait_mult(data, "work_speed_mult")


func trait_gather_mult(data: GameData) -> float:
	return trait_mult(data, "gather_speed_mult")


func trait_build_mult(data: GameData) -> float:
	return trait_mult(data, "build_speed_mult")


func trait_research_mult(data: GameData) -> float:
	return trait_mult(data, "research_speed_mult")


func trait_movement_mult(data: GameData) -> float:
	return trait_mult(data, "movement_speed_mult")


func trait_carry_add(data: GameData) -> int:
	return int(round(trait_add(data, "carry_capacity_add")))


func trait_hp_add(data: GameData) -> int:
	return int(round(trait_add(data, "max_hp_add")))


func trait_joy_bonus(data: GameData) -> float:
	return trait_add(data, "joy_bonus")


## Множитель рубки дерева от экипировки (modifiers.woodcut_mult, напр. топор лесоруба).
## Применяется в GatherSystem._chop_wood; на другие работы не влияет.
func woodcut_mult(data: GameData) -> float:
	var total: float = 1.0
	for slot: String in EQUIP_SLOTS:
		var item_id: String = item_in_slot(slot)
		if item_id == "":
			continue
		var entry: Dictionary = data.item_entry(item_id)
		if entry.is_empty():
			continue
		var mods: Dictionary = entry.get("modifiers", {}) as Dictionary
		var raw: Variant = mods.get("woodcut_mult", 1.0)
		if typeof(raw) == TYPE_FLOAT or typeof(raw) == TYPE_INT:
			total *= float(raw)
	return total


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
	auto_order = false
	chop_progress = 0.0
	haul_source_cell = Vector2i(-1, -1)
	hunt_cooldown = 0.0
	travel_target_sector = -1
	travel_target_cell = Vector2i(-1, -1)


## v18: ручной приказ игрока отменяет авто-сон/авто-отдых/авто-работу и старый авто-путь.
## Вызывается при назначении GATHER/BUILD/ASSIGN_BUILD/UPGRADE до _send_near, чтобы
## колонист, шедший спать, не продолжал старый путь к кровати и не игнорировал приказ.
func cancel_auto_order_for_player_order() -> void:
	if auto_order or order_kind == ORDER_SLEEP or order_kind == ORDER_REST:
		path.clear()
		move_progress = 0.0
		blocked_ticks = 0
		render_pos = Vector2(cell.x, cell.y)
	auto_order = false


## Есть ли хоть один ненулевой приоритет работы (для авто-fallback новых колонистов).
func has_any_priority() -> bool:
	for k: Variant in priorities.keys():
		if int(priorities[k]) > 0:
			return true
	return false


func clear_orders() -> void:
	path.clear()
	move_progress = 0.0
	blocked_ticks = 0
	render_pos = Vector2(cell.x, cell.y)
	clear_work_order()
	patrol_points.clear()
	patrol_index = 0
	order_queue.clear()
	eat_resume = {}


## Этап R: положить предметы в руки. Возвращает сколько реально взято (с учётом вместимости).
func carry_add(res_id: String, amount: int) -> int:
	if amount <= 0 or carry_capacity <= 0:
		return 0
	if carry_amount > 0 and carry_type != res_id:
		return 0
	var free: int = maxi(0, carry_capacity - carry_amount)
	var take: int = mini(amount, free)
	if take <= 0:
		return 0
	carry_type = res_id
	carry_amount += take
	return take


## Этап R: забрать из рук до amount предметов. Возвращает {"type", "amount"}.
func carry_take(amount: int) -> Dictionary:
	var take: int = clampi(amount, 0, carry_amount)
	var out: Dictionary = {"type": carry_type, "amount": take}
	carry_amount -= take
	if carry_amount <= 0:
		carry_amount = 0
		carry_type = ""
	return out


func carry_is_full() -> bool:
	return carry_amount >= carry_capacity


# ---------------------------------------------------------------- Этап A: время суток

## Час суток для тика: (tick % ticks_per_day) * hours_per_day / ticks_per_day.
## Только целые числа: дробей для выбора блока расписания нет.
static func hour_of_day(tick: int, data: GameData) -> int:
	var tpd: int = maxi(1, data.ticks_per_day())
	var hours: int = data.schedule_hours_per_day()
	# v18: старт утром — tick 0 при start_hour=8 это 08:00.
	var t: int = posmod(tick + data.calendar_offset_ticks(), tpd)
	return int((t * hours) / tpd) % hours


## Индекс дня недели для тика (0..days_per_week-1).
static func weekday_index(tick: int, data: GameData) -> int:
	return int(data.calendar_day_index(tick)) % data.days_per_week()


## Вид дня для тика: "weekend", если день недели — выходной (schedule.weekend_weekday_index), иначе "weekday".
static func day_kind_at(tick: int, data: GameData) -> String:
	return data.day_kind_for_weekday(weekday_index(tick, data))


## Расписание по умолчанию: шаблоны всех видов дня из data/schedule.json (копии массивов).
static func default_schedule(data: GameData) -> Dictionary:
	var out: Dictionary = {}
	for kind: String in data.day_kind_ids():
		var tpl: Array[String] = data.day_kind_template(kind)
		if tpl.is_empty():
			continue
		var arr: Array = []
		for b: String in tpl:
			arr.append(b)
		out[kind] = arr
	return out


## Приоритеты по умолчанию: все виды работ со значением default из data/work_priorities.json (0 — выключено).
static func default_priorities(data: GameData) -> Dictionary:
	var out: Dictionary = {}
	var value: int = data.work_priority_default()
	for w: String in data.work_type_ids():
		out[w] = value
	return out


# ---------------------------------------------------------------- Этап A: расписание и приоритеты колониста

## Блок расписания в час hour для вида дня day_kind ("" — данных нет).
func schedule_block_at(day_kind: String, hour: int) -> String:
	var arr: Variant = schedule.get(day_kind, null)
	if not (arr is Array):
		return ""
	var list: Array = arr as Array
	if hour < 0 or hour >= list.size():
		return ""
	return String(list[hour])


## Поставить блок в час hour вида дня day_kind. Возвращает true, если значение изменилось.
func set_schedule_block(day_kind: String, hour: int, block: String) -> bool:
	var arr: Variant = schedule.get(day_kind, null)
	if not (arr is Array):
		return false
	var list: Array = arr as Array
	if hour < 0 or hour >= list.size():
		return false
	if String(list[hour]) == block:
		return false
	list[hour] = block
	return true


## Этап D: эффективный блок для дня недели day_index (0 = понедельник) и часа hour.
## Сначала ищем переопределение в weekly_schedule, иначе — шаблон вида дня.
func weekly_block_at(day_index: int, hour: int, data: GameData) -> String:
	var days: int = maxi(1, data.days_per_week())
	var key: String = str(posmod(day_index, days))
	var raw: Variant = weekly_schedule.get(key, null)
	if raw is Array and hour >= 0 and hour < (raw as Array).size():
		var b: String = String((raw as Array)[hour])
		if b != "":
			return b
	var kind: String = data.day_kind_for_weekday(posmod(day_index, days))
	return schedule_block_at(kind, hour)


## Этап D: эффективный блок на текущем тике мира (день недели + час из world.tick).
func block_at_tick(tick: int, data: GameData) -> String:
	return weekly_block_at(weekday_index(tick, data), hour_of_day(tick, data), data)


## Этап D: изменить блок конкретного дня недели. Материализует 24 часа дня из шаблона,
## если день ещё не переопределён. Возвращает true, если значение изменилось.
func set_weekly_block(day_index: int, hour: int, block: String, data: GameData) -> bool:
	var days: int = maxi(1, data.days_per_week())
	if day_index < 0 or day_index >= days or hour < 0 or hour >= data.schedule_hours_per_day():
		return false
	var key: String = str(day_index)
	if not weekly_schedule.has(key):
		var arr: Array = []
		for h: int in range(data.schedule_hours_per_day()):
			arr.append(weekly_block_at(day_index, h, data))
		weekly_schedule[key] = arr
	var list: Array = weekly_schedule[key] as Array
	if String(list[hour]) == block:
		return false
	list[hour] = block
	return true


## Этап D: сколько часов блока block в конкретном дне недели с учётом переопределения.
func weekly_hours(day_index: int, block: String, data: GameData) -> int:
	var n: int = 0
	for h: int in range(data.schedule_hours_per_day()):
		if weekly_block_at(day_index, h, data) == block:
			n += 1
	return n


## Сколько часов блока block в шаблоне вида дня.
func schedule_hours(day_kind: String, block: String) -> int:
	var arr: Variant = schedule.get(day_kind, null)
	if not (arr is Array):
		return 0
	var n: int = 0
	for b: Variant in (arr as Array):
		if String(b) == block:
			n += 1
	return n


## Часы сна в шаблоне вида дня.
func sleep_hours(day_kind: String) -> int:
	return schedule_hours(day_kind, BLOCK_SLEEP)


## Приоритет вида работы (0 — выключено; нет записи — 0).
func priority_of(work_type: String) -> int:
	return int(priorities.get(work_type, 0))


## Поставить приоритет вида работы. Возвращает true, если значение изменилось.
func set_priority(work_type: String, value: int) -> bool:
	if priorities.has(work_type) and int(priorities[work_type]) == value:
		return false
	priorities[work_type] = value
	return true


# ---------------------------------------------------------------- Этап A: сериализация юнита

## Юнит в словарь (сохранение/сеть). from_dict(to_dict()) — полный round-trip.
## v17: множитель скорости работы от усталости: 1.0 при debt=0 -> 1-0.35=0.65 при debt=1.
func fatigue_work_mult(data: GameData) -> float:
	var penalty: float = data.fatigue_cfg("work_speed_penalty", 0.35) if data != null else 0.35
	return clampf(1.0 - penalty * clampf(sleep_debt, 0.0, 1.0), 0.0, 1.0)


## v17: сколько вычесть из цели радости (NeedsSystem): 0 при debt=0 -> 30 при debt=1.
func fatigue_joy_penalty(data: GameData) -> float:
	var p: float = data.fatigue_cfg("joy_penalty", 30.0) if data != null else 30.0
	return maxf(p, 0.0) * clampf(sleep_debt, 0.0, 1.0)


func to_dict() -> Dictionary:
	var path_arr: Array = []
	for p: Vector2i in path:
		path_arr.append([p.x, p.y])
	var patrol_arr: Array = []
	for pp: Vector2i in patrol_points:
		patrol_arr.append([pp.x, pp.y])
	return {
		"id": id,
		"owner": owner,
		"sector_id": sector_id,
		"squad_id": squad_id,
		"type_id": type_id,
		"colony_id": colony_id,
		"cell": [cell.x, cell.y],
		"hp": hp,
		"max_hp": max_hp,
		"satiety": satiety,
		"joy": joy,
		"sleep_debt": sleep_debt,
		"idle_ticks": idle_ticks,
		"idle_cell": [idle_cell.x, idle_cell.y],
		"equipment": equipment.duplicate(true),
		"skills": skills.duplicate(true),
		"skill_xp": skill_xp.duplicate(true),
		"name": name,
		"gender": gender,
		"age": age,
		"schedule": schedule.duplicate(true),
		"weekly_schedule": weekly_schedule.duplicate(true),
		"priorities": priorities.duplicate(true),
		"order_kind": order_kind,
		"order_cell": [order_cell.x, order_cell.y],
		"order_task_id": order_task_id,
		"order_job": order_job,
		"order_skill": order_skill,
		"auto_order": auto_order,
		"travel_target_sector": travel_target_sector,
		"travel_target_cell": [travel_target_cell.x, travel_target_cell.y],
		"carry_type": carry_type,
		"carry_amount": carry_amount,
		"carry_capacity": carry_capacity,
		"origin_id": origin_id,
		"origin_title": origin_title,
		"traits": traits.duplicate(),
		"trait_points": trait_points,
		"starting_bonus": starting_bonus.duplicate(true),
		"chop_progress": chop_progress,
		"haul_source_cell": [haul_source_cell.x, haul_source_cell.y],
		"hunt_cooldown": hunt_cooldown,
		"hunt_hides_pending": hunt_hides_pending,
		# Полное состояние движения/дозора/очереди приказов — для сейвов и сети.
		"path": path_arr,
		"move_progress": move_progress,
		"blocked_ticks": blocked_ticks,
		"speed": speed,
		"in_combat": in_combat,
		"order_queue": order_queue.duplicate(true),
		"patrol_points": patrol_arr,
		"patrol_index": patrol_index,
		"eat_resume": eat_resume.duplicate(true),
	}


## Восстановить юнит из словаря to_dict().
func from_dict(d: Dictionary) -> void:
	id = int(d.get("id", 0))
	owner = int(d.get("owner", 0))
	sector_id = int(d.get("sector_id", 0))
	squad_id = int(d.get("squad_id", 0))
	type_id = String(d.get("type_id", ""))
	colony_id = int(d.get("colony_id", 0))
	var c: Array = d.get("cell", [0, 0]) as Array
	if c.size() >= 2:
		cell = Vector2i(int(c[0]), int(c[1]))
	render_pos = Vector2(cell.x, cell.y)
	hp = float(d.get("hp", 0.0))
	max_hp = float(d.get("max_hp", 0.0))
	satiety = float(d.get("satiety", 1.0))
	joy = clampf(float(d.get("joy", 50.0)), 1.0, 100.0)
	sleep_debt = clampf(float(d.get("sleep_debt", 0.0)), 0.0, 1.0)
	idle_ticks = maxi(0, int(d.get("idle_ticks", 0)))
	var idle_raw: Variant = d.get("idle_cell", null)
	if idle_raw is Array and (idle_raw as Array).size() >= 2:
		idle_cell = Vector2i(int((idle_raw as Array)[0]), int((idle_raw as Array)[1]))
	elif idle_raw is Vector2i:
		idle_cell = idle_raw as Vector2i
	else:
		idle_cell = cell  # старые сейвы: считаем, что счётчик набран в текущей клетке
	equipment = (d.get("equipment", {}) as Dictionary).duplicate(true)
	skills = (d.get("skills", {}) as Dictionary).duplicate(true)
	skill_xp = (d.get("skill_xp", {}) as Dictionary).duplicate(true)
	name = String(d.get("name", ""))
	gender = String(d.get("gender", ""))
	age = int(d.get("age", 0))
	schedule = (d.get("schedule", {}) as Dictionary).duplicate(true)
	weekly_schedule = (d.get("weekly_schedule", {}) as Dictionary).duplicate(true)
	priorities = (d.get("priorities", {}) as Dictionary).duplicate(true)
	order_kind = String(d.get("order_kind", ""))
	var oc: Array = d.get("order_cell", [-1, -1]) as Array
	if oc.size() >= 2:
		order_cell = Vector2i(int(oc[0]), int(oc[1]))
	order_task_id = int(d.get("order_task_id", 0))
	order_job = String(d.get("order_job", ""))
	order_skill = String(d.get("order_skill", ""))
	auto_order = bool(d.get("auto_order", false))
	travel_target_sector = int(d.get("travel_target_sector", -1))
	var tc: Array = d.get("travel_target_cell", [-1, -1]) as Array
	if tc.size() >= 2:
		travel_target_cell = Vector2i(int(tc[0]), int(tc[1]))
	carry_type = String(d.get("carry_type", ""))
	carry_amount = int(d.get("carry_amount", 0))
	carry_capacity = int(d.get("carry_capacity", 5))
	origin_id = String(d.get("origin_id", ""))
	origin_title = String(d.get("origin_title", ""))
	origin_id = String(d.get("origin_id", ""))
	traits.clear()
	for tr: Variant in (d.get("traits", []) as Array):
		traits.append(String(tr))
	trait_points = int(d.get("trait_points", 0))
	starting_bonus = (d.get("starting_bonus", {}) as Dictionary).duplicate(true)
	chop_progress = float(d.get("chop_progress", 0.0))
	var hsc: Array = d.get("haul_source_cell", [-1, -1]) as Array
	if hsc.size() >= 2:
		haul_source_cell = Vector2i(int(hsc[0]), int(hsc[1]))
	hunt_cooldown = float(d.get("hunt_cooldown", 0.0))
	hunt_hides_pending = int(d.get("hunt_hides_pending", 0))
	# Полное состояние движения/дозора/очереди приказов (сейвы/сеть).
	path.clear()
	for p3: Variant in (d.get("path", []) as Array):
		if p3 is Vector2i:
			path.append(p3 as Vector2i)
		elif p3 is Array and (p3 as Array).size() >= 2:
			path.append(Vector2i(int(p3[0]), int(p3[1])))
	move_progress = float(d.get("move_progress", 0.0))
	blocked_ticks = int(d.get("blocked_ticks", 0))
	speed = float(d.get("speed", 2.0))
	in_combat = bool(d.get("in_combat", false))
	order_queue.clear()
	for qv: Variant in (d.get("order_queue", []) as Array):
		if qv is Dictionary:
			order_queue.append((qv as Dictionary).duplicate(true))
	patrol_points.clear()
	for pv: Variant in (d.get("patrol_points", []) as Array):
		if pv is Vector2i:
			patrol_points.append(pv as Vector2i)
		elif pv is Array and (pv as Array).size() >= 2:
			patrol_points.append(Vector2i(int(pv[0]), int(pv[1])))
	patrol_index = int(d.get("patrol_index", 0))
	eat_resume = (d.get("eat_resume", {}) as Dictionary).duplicate(true)
