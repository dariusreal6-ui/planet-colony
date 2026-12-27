class_name NeedsSystem
extends SimSystem
## Потребности (этап 5, раздел 3 шаг 3 и раздел 4.1): сытость S в [0, 1], еда, здоровье.
##  - каждый тик S уменьшается на c / D (c — consumption из colonists.json, D — ticks_per_day из config.json);
##  - при S ниже hunger_threshold колонист бросает работу (приказ запоминается в eat_resume),
##    идёт к складу своей колонии и ест: еда списывается со склада, S растёт на satiety_gain;
##  - при S == 0 здоровье падает на hp_loss_per_second_at_zero из needs.json (в секунду);
##  - смерть -> world.remove_unit (экипировка остаётся на клетке).
## Числа только из data/needs.json и data/config.json.

var _data: GameData = null
var _movement: MovementSystem = null


func _init(data: GameData, movement: MovementSystem = null) -> void:
	_data = data
	_movement = movement


func system_name() -> String:
	return "needs"


func tick(world: WorldState, dt: float) -> void:
	var ids: Array = world.units.keys()
	ids.sort()
	var ticks_per_day: float = float(maxi(1, _data.ticks_per_day()))
	for key: Variant in ids:
		if not world.units.has(key):
			continue
		var u: Unit = world.units[key] as Unit
		if u == null or not u.is_colonist():
			continue
		var consumption: float = float(_data.colonist_entry(u.type_id).get("consumption", 1.0))
		# Падение сытости за тик: c / D.
		u.satiety = clampf(u.satiety - consumption / ticks_per_day, 0.0, 1.0)
		if u.satiety <= 0.0:
			_starve(world, u, dt)
		var hunger: float = float(_data.needs_cfg("satiety").get("hunger_threshold", 0.6))
		if u.order_kind != Unit.ORDER_EAT and u.satiety < hunger:
			_start_eat(world, u)
		if u.order_kind == Unit.ORDER_EAT:
			_tick_eat(world, u)
		# v17: усталость. Бодрствует (в т.ч. работает/идёт) — долг сна растёт;
		# спит — восстанавливается быстрее, отдыхает — медленнее. 0..1, без RNG.
		var f_hours: float = dt * _data.game_hours_per_second()
		if u.order_kind == Unit.ORDER_SLEEP:
			u.sleep_debt = maxf(0.0, u.sleep_debt - _data.fatigue_cfg("sleep_per_hour", 0.14) * f_hours)
		elif u.order_kind == Unit.ORDER_REST:
			u.sleep_debt = maxf(0.0, u.sleep_debt - _data.fatigue_cfg("rest_per_hour", 0.07) * f_hours)
		else:
			u.sleep_debt = minf(1.0, u.sleep_debt + _data.fatigue_cfg("awake_per_hour", 0.05) * f_hours)
		# Радость 1..100: детерминированно от сытости, здоровья и занятия
		# (сон/отдых/еда повышают, голод/бой/безделье понижают). Без RNG.
		var hp_frac: float = clampf(u.hp / maxf(u.max_hp, 1.0), 0.0, 1.0)
		var joy_target: float = 45.0 + (u.satiety - 0.5) * 36.0 + (hp_frac - 0.5) * 30.0
		joy_target += u.trait_joy_bonus(_data)
		# v17: усталость снижает настроение (0 при debt=0 -> -30 при debt=1).
		joy_target -= u.fatigue_joy_penalty(_data)
		if u.order_kind == Unit.ORDER_SLEEP:
			joy_target += 10.0
		elif u.order_kind == Unit.ORDER_REST:
			joy_target += 7.0
		elif u.order_kind == Unit.ORDER_EAT:
			joy_target += 5.0
		elif u.order_kind == Unit.ORDER_NONE or u.order_kind == Unit.ORDER_HOLD:
			joy_target += 2.0
		if u.satiety < hunger:
			joy_target -= 10.0
		if u.in_combat:
			joy_target -= 12.0
		joy_target = clampf(joy_target, 1.0, 100.0)
		u.joy = clampf(u.joy + (joy_target - u.joy) * 0.04, 1.0, 100.0)


## Голод при S == 0: потеря здоровья (в секунду) и смерть.
func _starve(world: WorldState, u: Unit, dt: float) -> void:
	var loss: float = float(_data.needs_cfg("health").get("hp_loss_per_second_at_zero", 0.5))
	u.hp = maxf(u.hp - loss * dt, 0.0)
	if u.hp <= 0.0:
		world.remove_unit(u)


## Колонист голоден: запомнить текущий приказ и идти к складу колонии.
func _start_eat(world: WorldState, u: Unit) -> void:
	var colony: Colony = _colony_of(world, u)
	if colony == null:
		# Причина в журнал отладки (этап 2): голоден, но есть негде — не приписан к поселению.
		world.log_decision(u, "eat", "голоден, но не приписан к поселению")
		return
	world.log_decision(u, "eat", "сытость %.2f ниже порога — идёт есть" % u.satiety)
	u.eat_resume = {
		"kind": u.order_kind,
		"cell_x": u.order_cell.x,
		"cell_y": u.order_cell.y,
		"task": u.order_task_id,
		"job": u.order_job,
		"skill": u.order_skill,
		"auto": u.auto_order,
	}
	u.clear_work_order()
	u.patrol_points.clear()
	u.order_kind = Unit.ORDER_EAT
	u.order_task_id = colony.id
	u.order_cell = colony.cell
	if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
		if _movement != null:
			_movement.issue_move(world, u, colony.cell)


## Еда: рядом со складом (центром колонии) списать еду и поднять сытость.
func _tick_eat(world: WorldState, u: Unit) -> void:
	var colony: Colony = world.get_colony(u.order_task_id)
	if colony == null:
		u.clear_orders()
		return
	if maxi(absi(u.cell.x - colony.cell.x), absi(u.cell.y - colony.cell.y)) > 1:
		if _movement != null and not u.is_moving():
			_movement.issue_move(world, u, colony.cell)
		return
	var eat: Dictionary = _data.needs_cfg("eat")
	var gain: float = float(eat.get("satiety_gain", 0.25))
	var cost: float = gain * float(eat.get("food_per_satiety", 2.0))
	# Бережное потребление: сначала ягоды/мясо (food_value из resources.json), затем food.
	# Одна порция = cost «еды-эквивалента»; например, ягод нужно cost / 0.7.
	var order: Array = eat.get("source_order", ["food"]) as Array
	var paid: bool = false
	for raw: Variant in order:
		var rid: String = String(raw)
		var entry: Dictionary = _data.resource_entry(rid)
		if entry.is_empty():
			continue
		var food_value: float = float(entry.get("food_value", 1.0))
		if food_value <= 0.0:
			continue
		var need: float = cost / food_value
		if colony.stock_of(rid) + 1e-6 < need:
			continue
		if colony.pay({rid: need}):
			paid = true
			# Пиршественные блюда/напитки (resources.json -> joy_bonus) сразу поднимают радость;
			# технология «Пиршество» (tavern_joy_bonus) усиливает этот бонус.
			var joy_bonus: float = float(entry.get("joy_bonus", 0.0))
			if joy_bonus > 0.0:
				joy_bonus *= TechnologyEffects.tavern_joy_bonus(world, u.owner, _data)
				u.joy = clampf(u.joy + joy_bonus, 1.0, 100.0)
			world.log_decision(u, "eat", "съел %.2f %s (сытость +%.2f, радость +%.1f)" % [need, String(entry.get("title", rid)), gain, joy_bonus])
			break
	if not paid:
		return  # еды нет — колонист ждёт у склада (при S = 0 теряет здоровье)
	u.satiety = clampf(u.satiety + gain, 0.0, 1.0)
	_resume(world, u)


## Восстановить приказ, который был до голода.
func _resume(world: WorldState, u: Unit) -> void:
	var resume: Dictionary = u.eat_resume
	u.eat_resume = {}
	u.order_kind = Unit.ORDER_NONE
	u.order_cell = Vector2i(-1, -1)
	u.order_task_id = 0
	u.order_job = ""
	u.order_skill = ""
	if resume.is_empty():
		return
	var kind: String = String(resume.get("kind", ""))
	if kind == "" or kind == Unit.ORDER_EAT:
		return
	u.order_kind = kind
	u.order_cell = Vector2i(int(resume.get("cell_x", -1)), int(resume.get("cell_y", -1)))
	u.order_task_id = int(resume.get("task", 0))
	u.order_job = String(resume.get("job", ""))
	u.order_skill = String(resume.get("skill", ""))
	u.auto_order = bool(resume.get("auto", false))
	if (kind == Unit.ORDER_GATHER or kind == Unit.ORDER_BUILD or kind == Unit.ORDER_PRODUCE or kind == Unit.ORDER_HAUL \
		or kind == Unit.ORDER_MINE or kind == Unit.ORDER_FORAGE_HAUL or kind == Unit.ORDER_HUNT or kind == Unit.ORDER_HUNT_HAUL \
		or kind == Unit.ORDER_CARRY) and _movement != null:
		if maxi(absi(u.cell.x - u.order_cell.x), absi(u.cell.y - u.order_cell.y)) > 1:
			_movement.issue_move(world, u, u.order_cell)


## Колония колониста (по colony_id; если не приписан — первая колония владельца в секторе).
func _colony_of(world: WorldState, u: Unit) -> Colony:
	var colony: Colony = world.get_colony(u.colony_id)
	if colony != null:
		return colony
	for c: Colony in world.colonies_of(u.owner):
		if c.sector_id == u.sector_id:
			return c
	return null
