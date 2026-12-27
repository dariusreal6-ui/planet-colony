class_name ProductionSystem
extends SimSystem
## Производство (этап 5, раздел 3 шаг 8 и раздел 4.4): рецепты из data/recipes.json.
##  - у готового здания с recipe_id работники (ORDER_PRODUCE, order_task_id = id здания)
##    в пределах 1 клетки копят прогресс рецепта;
##  - скорость = rate_per_level(навык рецепта) * уровень * work_speed(m(S), предметы);
##  - в начале цикла проверяются вход (input) и условие bill.max_stock («делать, пока на складе
##    меньше N»): нет входа -> idle_reason "no input", склад полон -> "stock full";
##  - нет работника -> idle_reason "no worker"; нет рецепта -> "no recipe";
##  - по завершении: списывается вход, добавляется выход с учётом качества
##    (1 + quality_per_level * (уровень - 1), не выше max_quality);
##  - шанс брака: max(scrap.min, scrap.base - scrap.per_level * уровень) — бросок DetRng системы.
## Числа только из data/recipes.json, data/skills.json, data/needs.json.

var _data: GameData = null


func _init(data: GameData) -> void:
	_data = data


func system_name() -> String:
	return "production"


func tick(world: WorldState, dt: float) -> void:
	var ids: Array = world.buildings.keys()
	ids.sort()
	for key: Variant in ids:
		var b: Building = world.buildings[key] as Building
		if b == null or not b.complete:
			continue
		_tick_building(world, b, dt)


func _tick_building(world: WorldState, b: Building, dt: float) -> void:
	var entry: Dictionary = _data.building_entry(b.type_id)
	# Авто-рецепт: если у здания рецепт не задан, но есть default_recipe — берём его.
	if b.recipe_id == "" and String(entry.get("default_recipe", "")) != "":
		b.recipe_id = String(entry.get("default_recipe", ""))
	if b.recipe_id == "":
		b.idle_reason = "no recipe"
		return
	var recipe: Dictionary = _data.recipe_entry(b.recipe_id)
	if recipe.is_empty():
		b.idle_reason = "no recipe"
		return
	var colony: Colony = world.get_colony(b.colony_id)
	if colony == null:
		return
	var owner_id: int = colony.owner
	var req_tech: String = String(recipe.get("requires_tech", ""))
	if req_tech != "" and not world.has_tech(req_tech, owner_id):
		b.idle_reason = "tech required"
		return
	# Работники у здания: ORDER_PRODUCE, рядом (Чебышёв <= 1), навык рецепта достаточен.
	var workers: Array[Unit] = _workers_of(world, b)
	var req: Dictionary = recipe
	var skill: String = _data.requires_skill(req)
	var total_rate: float = 0.0
	var best_level: int = 0
	for u: Unit in workers:
		var level: int = u.skill_level(skill)
		if skill != "" and data_requires_fail(req, level):
			continue
		total_rate += _data.skill_rate_per_level(skill) * float(maxi(level, 1)) * float(u.stats(_data).get("work_speed", 1.0))
		if level > best_level:
			best_level = level
	if total_rate <= 0.0:
		b.idle_reason = "no worker"
		return
	# Начало нового цикла: проверка входа и условия bill.
	var output: Dictionary = recipe.get("output", {}) as Dictionary
	var bill: Dictionary = recipe.get("bill", {}) as Dictionary
	if b.recipe_progress <= 0.0:
		var max_stock: float = float(bill.get("max_stock", 0.0))
		if max_stock > 0.0:
			var stock_now: float = world.player_stock_of(owner_id, _first_key(output))
			if stock_now >= max_stock:
				b.idle_reason = "stock full"
				return
		var input: Dictionary = recipe.get("input", {}) as Dictionary
		if not world.player_can_pay(owner_id, input):
			b.idle_reason = "no input"
			return
		if not world.player_pay(owner_id, input):
			b.idle_reason = "no input"
			return
		b.idle_reason = ""
	b.recipe_progress += total_rate * dt
	var needed: float = maxf(float(recipe.get("time", 1.0)), 0.001)
	if b.recipe_progress < needed:
		return
	b.recipe_progress = 0.0
	# Брак: шанс зависит от уровня навыка (DetRng системы).
	var scrap: Dictionary = recipe.get("scrap", {}) as Dictionary
	var scrap_chance: float = maxf(float(scrap.get("base", 0.0)) - float(scrap.get("per_level", 0.0)) * float(best_level), float(scrap.get("min", 0.0)))
	if scrap_chance > 0.0 and world.rng_for_system("production").chance(scrap_chance):
		return  # брак: вход списан, выхода нет
	var quality: float = clampf(1.0 + float(recipe.get("quality_per_level", 0.0)) * float(maxi(best_level - 1, 0)) \
		+ TechnologyEffects.recipe_quality_bonus(world, owner_id, b.recipe_id, _data), 1.0, float(recipe.get("max_quality", 1.0)))
	_add_to_store(world, owner_id, colony, output, quality, b)


## Работники здания: ORDER_PRODUCE, order_task_id == building.id, рядом (Чебышёв <= 1).
func _workers_of(world: WorldState, b: Building) -> Array[Unit]:
	var out: Array[Unit] = []
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = world.units[key] as Unit
		if u == null or u.order_kind != Unit.ORDER_PRODUCE or u.order_task_id != b.id:
			continue
		if u.sector_id != b.sector_id:
			continue
		if maxi(absi(u.cell.x - b.cell.x), absi(u.cell.y - b.cell.y)) > 1:
			continue
		out.append(u)
	return out


## Нужен ли уровень выше (обёртка: правило уровня 0 в данных рецепта).
func data_requires_fail(entry: Dictionary, level: int) -> bool:
	return _data.requires_failure(entry, level) != ""


func _first_key(d: Dictionary) -> String:
	var keys: Array = d.keys()
	keys.sort()
	if keys.is_empty():
		return ""
	return String(keys[0])


## Положить выход рецепта на склад игрока (с учётом качества).
func _add_to_store(world: WorldState, player_id: int, colony: Colony, output: Dictionary, quality: float, building: Building = null) -> void:
	var piles: Array[Stockpile] = world.stockpiles_of(player_id)
	var out_mult: float = TechnologyEffects.recipe_output_mult(world, player_id, building.recipe_id if building != null else "", _data)
	for res_id: Variant in output.keys():
		var amount: float = float(output[res_id]) * quality * out_mult
		if amount <= 0.0:
			continue
		if not piles.is_empty():
			piles[0].add_stock(String(res_id), amount)
		else:
			colony.add_stock(String(res_id), amount)
		# Этап R: учёт выработанной продукции в складских ячейках самого здания.
		if building != null:
			var rid: String = String(res_id)
			if building.storage.has(rid) or building.storage.size() < building.storage_slots:
				building.storage[rid] = float(building.storage.get(rid, 0.0)) + amount
