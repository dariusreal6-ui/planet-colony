class_name CombatSystem
extends SimSystem
## Бой (этап 5, раздел 3 шаг 6 и раздел 4.5) — минимальная рабочая версия.
## Полная логика (дальность, укрытия, построения) остаётся на следующие этапы.
##
## Правила:
##  - урон в секунду = Unit.stats(data)["damage"] — ОДНА функция характеристик
##    (база combat.json + навык melee/shooting + предметы) * m(S) сытости;
##  - броня цели поглощает armor_absorb * armor из combat.json; урон не ниже
##    min_damage_ratio от исходного;
##  - атакуют юниты с приказом ORDER_ATTACK (цель order_task_id) или ORDER_ATTACK_MOVE
##    (ближайший враг в радиусе attack_move_range);
##  - опыт навыка боя: xp_per_damage * нанесённый урон;
##  - unit.in_combat = true у всех участников этого тика (экипировку в бою не меняют);
##  - смерть: world.remove_unit — экипировка остаётся на клетке (dropped_items).
## Числа только из data/combat.json и data/skills.json.

var _data: GameData = null
## Статистика для отладочных тестов.
var last_hits: int = 0


func _init(data: GameData = null) -> void:
	_data = data


func system_name() -> String:
	return "combat"


func tick(world: WorldState, dt: float) -> void:
	last_hits = 0
	if _data == null:
		return
	# Флаг «в бою» пересчитывается каждый тик.
	var clear_ids: Array = world.units.keys()
	clear_ids.sort()
	for key: Variant in clear_ids:
		var u: Unit = world.units[key] as Unit
		if u != null:
			u.in_combat = false
	var cfg: Dictionary = _data.combat_cfg()
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		if not world.units.has(key):
			continue
		var u: Unit = world.units[key] as Unit
		if u == null or u.is_dead():
			continue
		if u.order_kind == Unit.ORDER_ATTACK:
			_tick_attack_order(world, u, cfg, dt)
		elif u.order_kind == Unit.ORDER_ATTACK_MOVE:
			_tick_attack_move(world, u, cfg, dt)


## Приказ ATTACK: атаковать конкретную цель (order_task_id).
func _tick_attack_order(world: WorldState, u: Unit, cfg: Dictionary, dt: float) -> void:
	var target: Unit = world.units.get(u.order_task_id, null) as Unit
	if target == null or target.is_dead() or target.owner == u.owner:
		u.order_kind = Unit.ORDER_NONE
		u.order_task_id = 0
		u.order_cell = Vector2i(-1, -1)
		return
	var dist: int = maxi(absi(u.cell.x - target.cell.x), absi(u.cell.y - target.cell.y))
	if target.sector_id != u.sector_id:
		# Этап G: ближний бой через границу — по мировому расстоянию между клетками.
		var gdist: int = WorldCoords.axial_distance(world.planet, u.sector_id, u.cell, target.sector_id, target.cell)
		if gdist > maxi(1, int(ceil(float(cfg.get("range_melee", 1.0))))):
			return
	elif dist > 1:
		return  # ещё идёт к цели
	_strike(world, u, target, cfg, dt)


## Атака-марш: атаковать ближайшего врага в радиусе attack_move_range.
func _tick_attack_move(world: WorldState, u: Unit, cfg: Dictionary, dt: float) -> void:
	var reach: float = float(cfg.get("attack_move_range", 1.0))
	var target: Unit = _nearest_enemy(world, u, reach)
	if target == null:
		return
	_strike(world, u, target, cfg, dt)


func _nearest_enemy(world: WorldState, u: Unit, reach: float) -> Unit:
	var best: Unit = null
	var best_dist: float = 1e9
	var ids: Array = world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var other: Unit = world.units[key] as Unit
		if other == null or other == u or other.is_dead():
			continue
		if other.owner == u.owner:
			continue
		var d: float = float(maxi(absi(other.cell.x - u.cell.x), absi(other.cell.y - u.cell.y)))
		if other.sector_id != u.sector_id:
			# Этап G: враг в соседнем гексе — расстояние по мировому пространству.
			var cur: Sector = world.get_sector(u.sector_id)
			if cur == null or not cur.neighbors.has(other.sector_id):
				continue
			d = float(WorldCoords.axial_distance(world.planet, u.sector_id, u.cell, other.sector_id, other.cell))
		if d <= reach and d < best_dist:
			best = other
			best_dist = d
	return best


## Удар: урон из Unit.stats() (уже с m(S)), броня цели, опыт, смерть.
func _strike(world: WorldState, attacker: Unit, target: Unit, cfg: Dictionary, dt: float) -> void:
	var atk_stats: Dictionary = attacker.stats(_data)
	var raw: float = float(atk_stats.get("damage", 0.0)) * dt
	if raw <= 0.0:
		return
	var def_stats: Dictionary = target.stats(_data)
	var absorb: float = float(cfg.get("armor_absorb", 1.0)) * float(def_stats.get("armor", 0.0)) * dt
	var min_ratio: float = float(cfg.get("min_damage_ratio", 0.15))
	var damage: float = maxf(raw - absorb, raw * min_ratio)
	damage = minf(damage, raw)
	target.hp = maxf(target.hp - damage, 0.0)
	attacker.in_combat = true
	target.in_combat = true
	last_hits += 1
	# Опыт навыка боя — по навыку оружия (damage_skill предмета или melee).
	var xp: float = damage * float(cfg.get("xp_per_damage", 1.0))
	var skill: String = _combat_skill(attacker)
	if skill != "":
		attacker.add_skill_xp(skill, xp, _data)
	if target.hp <= 0.0:
		world.remove_unit(target)


## Навык боя атакующего: damage_skill экипированного оружия или melee.
func _combat_skill(u: Unit) -> String:
	var weapon: String = u.item_in_slot("weapon")
	if weapon != "":
		var entry: Dictionary = _data.item_entry(weapon)
		var ds: String = String(entry.get("damage_skill", ""))
		if ds != "":
			return ds
	return "melee"
