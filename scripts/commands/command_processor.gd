class_name CommandProcessor
extends RefCounted

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Единый слой обработки команд: валидирует команду и применяет её к состоянию мира.
## Отображение и UI не меняют мир напрямую — только через этот класс.
##
## Этап 5 (мультиплеер-заготовка):
##  - каждая команда несёт player_id, target_id/target_type, params, issued_tick, execute_tick (2.1);
##  - enqueue() кладёт команду в транспорт -> CommandQueue, тик исполнения = issued_tick + input_delay (2.2);
##  - авторитет: Process проверяет, что player_id владеет целевой сущностью (2.3), отказ "not_owner";
##  - правило уровня 0: отказ "skill_too_low: <навык> <есть> < <нужно>" (4.3).
##
## execute() — немедленный примитив (его вызывает шаг 0 тика Simulation и тесты);
## игровой код и UI обязаны звать enqueue().

var world: WorldState = null
var data: GameData = null
var sim: Simulation = null
## Транспорт команд (2.4). В этой версии — LocalTransport поверх CommandQueue мира.
var transport: LocalTransport = null
## Идёт ли сейчас тик (отладка/тесты).
var in_tick: bool = false

const RESULTS_LIMIT: int = 256

## Результат последней команды: {"ok": bool, "reason": String, ...}
var last_result: Dictionary = {}
## Журнал последних результатов (по одной записи на команду).
var results: Array[Dictionary] = []


func _init(p_world: WorldState, p_data: GameData, p_sim: Simulation) -> void:
	world = p_world
	data = p_data
	sim = p_sim
	transport = LocalTransport.new(p_world.command_queue, p_data.input_delay())


## Поставить команду на исполнение (так команды приходят от UI).
## issued_tick и seq подставляются здесь, execute_tick — транспортом (issued_tick + input_delay).
func enqueue(command: Command) -> void:
	if command == null:
		return
	# Этап 7: сетевая партия. Клиент НЕ исполняет команду локально — шлёт хосту-арбитру;
	# хост назначает seq/execute_tick, кладёт в свою очередь и рассылает всем клиентам.
	# Вне сети (сингл, тесты, лобби) — прежний путь LocalTransport.
	var net: Node = NetRefHelper.get_net()
	if net != null and bool(net.intercept_enqueue(command, world)):
		return
	if command.issued_tick < 0:
		command.issued_tick = world.tick
	if command.seq <= 0:
		command.seq = world.next_command_seq
		world.next_command_seq += 1
	if transport == null:
		transport = LocalTransport.new(world.command_queue, data.input_delay())
	transport.send_command(command)


## Записать результат отклонённой/исполненной на тике команды (например, "late_command").
func record_result(command: Command, result: Dictionary) -> void:
	last_result = result
	var entry: Dictionary = {
		"type": command.type if command != null else "",
		"player": command.player if command != null else 0,
		"ok": bool(result.get("ok", false)),
		"reason": String(result.get("reason", "")),
	}
	results.append(entry)
	if results.size() > RESULTS_LIMIT:
		results.pop_front()


## Немедленное исполнение команды (валидация + применение).
func execute(command: Command) -> Dictionary:
	var result: Dictionary = _execute_internal(command)
	# v16: агрегированное состояние отрядов (order_kind/cell/target, лидер) — производное от
	# приказов участников; обновляем после любой команды, чтобы HUD сразу видел актуальное.
	if world != null:
		world.refresh_all_squad_orders()
	# Метаданные для UI: по last_result панель понимает, результат какой команды показывать.
	if command != null:
		result["type"] = command.type
		if command.target_type == Command.TARGET_UNIT and not result.has("unit_id"):
			result["unit_id"] = command.target_id
	last_result = result
	return last_result


# ---------------------------------------------------------------- Проверка авторитета (2.3)

## Владеет ли player_id целевой сущностью команды. "" — владеет, иначе причина отказа.
func _check_authority(command: Command) -> String:
	var tt: String = command.target_type
	if tt == "":
		return ""
	if tt == Command.TARGET_UNIT:
		var u: Unit = world.units.get(command.target_id, null) as Unit
		if u == null or u.owner != command.player:
			return "not_owner"
	elif tt == Command.TARGET_BUILDING:
		var b: Building = world.get_building(command.target_id)
		if b == null:
			return "not_owner"
		var bc: Colony = world.get_colony(b.colony_id)
		if bc == null or bc.owner != command.player:
			return "not_owner"
	elif tt == Command.TARGET_COLONY:
		var c: Colony = world.get_colony(command.target_id)
		if c == null or c.owner != command.player:
			return "not_owner"
	elif tt == Command.TARGET_STOCKPILE:
		var sp: Stockpile = world.get_stockpile(command.target_id)
		if sp == null or sp.player_id != command.player:
			return "not_owner"
	elif tt == Command.TARGET_SECTOR:
		var s: Sector = world.get_sector(command.target_id)
		if s == null or s.owner != command.player:
			return "not_owner"
	# tech / job — не сущности мира: дерево и задания у каждого игрока свои.
	return ""


func _owns_units(player: int, unit_ids: Array[int]) -> bool:
	if unit_ids.is_empty():
		return false
	for uid: int in unit_ids:
		if not world.units.has(uid):
			return false
		if (world.units[uid] as Unit).owner != player:
			return false
	return true


func _execute_internal(command: Command) -> Dictionary:
	if command == null:
		return {"ok": false, "reason": "null command"}
	var t: String = command.type
	var authority: String = _check_authority(command)
	if authority != "":
		return {"ok": false, "reason": authority}
	# Команды, которым нужен отряд юнитов, проверяют владение. Стройка/стадия/основание
	# колонии, темп игры, исследование и рецепт могут прийти без юнитов.
	var needs_units: bool = t != Command.BUILD and t != Command.UPGRADE_COLONY \
		and t != Command.FOUND_COLONY and t != Command.TIME_CONTROL \
		and t != Command.START_RESEARCH and t != Command.CANCEL_RESEARCH \
		and t != Command.REMOVE_RESEARCH and t != Command.MOVE_RESEARCH \
		and t != Command.SET_RECIPE \
		and t != Command.FOUND_SETTLEMENT and t != Command.DESTROY_SETTLEMENT \
		and t != Command.RENAME_SETTLEMENT and t != Command.LOOT_SETTLEMENT \
		and t != Command.SEND_RESOURCES and t != Command.SET_ALLIANCE \
		and t != Command.EXPLORE and t != Command.INVADE_SETTLEMENT \
		and t != Command.DISMANTLE_BUILDING and t != Command.MOVE_BUILDING \
		and t != Command.UPGRADE_BUILDING \
		and t != Command.FORM_SQUAD and t != Command.DISBAND_SQUAD \
		and t != Command.SQUAD_MOVE and t != Command.SQUAD_ATTACK_MOVE \
		and t != Command.SQUAD_ATTACK and t != Command.SQUAD_STOP and t != Command.SQUAD_HOLD
	if needs_units:
		if not _owns_units(command.player, command.unit_ids):
			return {"ok": false, "reason": "not_owner"}
	elif t != Command.FORM_SQUAD and not command.unit_ids.is_empty() and not _owns_units(command.player, command.unit_ids):
		return {"ok": false, "reason": "not_owner"}
	if t == Command.MOVE:
		return _do_move(command)
	if t == Command.ATTACK_MOVE:
		return _do_attack_move(command)
	if t == Command.HOLD_POSITION:
		return _do_hold_position(command)
	if t == Command.STOP:
		return _do_stop(command)
	if t == Command.ATTACK:
		return _do_attack(command)
	if t == Command.PATROL:
		return _do_patrol(command)
	if t == Command.BUILD:
		return _do_build(command)
	if t == Command.ASSIGN_BUILD:
		return _do_assign_build(command)
	if t == Command.GATHER:
		return _do_gather(command)
	if t == Command.HUNT:
		return _do_hunt(command)
	if t == Command.RESEARCH:
		return _do_start_research(command)
	if t == Command.START_RESEARCH:
		return _do_start_research(command)
	if t == Command.CANCEL_RESEARCH or t == Command.REMOVE_RESEARCH:
		return _do_cancel_research(command)
	if t == Command.MOVE_RESEARCH:
		return _do_move_research(command)
	if t == Command.TEACH:
		return _do_teach(command)
	if t == Command.EQUIP_ITEM:
		return _do_equip_item(command)
	if t == Command.UNEQUIP_ITEM:
		return _do_unequip_item(command)
	if t == Command.SET_RECIPE:
		return _do_set_recipe(command)
	if t == Command.ODD_JOB:
		return _do_odd_job(command)
	if t == Command.FOUND_COLONY:
		return _do_found_colony(command)
	if t == Command.UPGRADE_COLONY:
		return _do_upgrade_colony(command)
	if t == Command.TIME_CONTROL:
		return _do_time(command)
	# Этап 6: команды глобальной карты (поселения, разведка, грабёж, вторжение).
	if t == Command.FOUND_SETTLEMENT:
		return _do_found_settlement(command)
	if t == Command.DESTROY_SETTLEMENT:
		return _do_destroy_settlement(command)
	if t == Command.RENAME_SETTLEMENT:
		return _do_rename_settlement(command)
	if t == Command.LOOT_SETTLEMENT:
		return _do_loot_settlement(command)
	if t == Command.INVADE_SETTLEMENT:
		return _do_invade_settlement(command)
	if t == Command.SEND_RESOURCES:
		return {"ok": false, "reason": "not_implemented"}
	if t == Command.SET_ALLIANCE:
		return {"ok": false, "reason": "not_implemented"}
	if t == Command.EXPLORE:
		return _do_explore(command)
	# Этап A: приоритеты работ и расписание колониста.
	if t == Command.SET_PRIORITY:
		return _do_set_priority(command)
	if t == Command.SET_SCHEDULE:
		return _do_set_schedule(command)
	if t == Command.SET_WEEKLY_BLOCK:
		return _do_set_weekly_block(command)
	if t == Command.TRAVEL:
		return _do_travel(command)
	if t == Command.DISMANTLE_BUILDING:
		return _do_dismantle_building(command)
	if t == Command.MOVE_BUILDING:
		return _do_move_building(command)
	if t == Command.UPGRADE_BUILDING:
		return _do_upgrade_building(command)
	# v16: отряды.
	if t == Command.FORM_SQUAD:
		return _do_form_squad(command)
	if t == Command.DISBAND_SQUAD:
		return _do_disband_squad(command)
	if t == Command.SQUAD_MOVE:
		return _do_squad_move(command, Unit.ORDER_MOVE)
	if t == Command.SQUAD_ATTACK_MOVE:
		return _do_squad_move(command, Unit.ORDER_ATTACK_MOVE)
	if t == Command.SQUAD_ATTACK:
		return _do_squad_attack(command)
	if t == Command.SQUAD_STOP:
		return _do_squad_stop(command)
	if t == Command.SQUAD_HOLD:
		return _do_squad_hold(command)
	return {"ok": false, "reason": "unknown command: " + t}


# ---------------------------------------------------------------- v16: отряды

func _do_form_squad(command: Command) -> Dictionary:
	var err: String = world.form_squad_failure(command.player, command.unit_ids)
	if err != "":
		return {"ok": false, "reason": err}
	var squad_name: String = String(command.params.get("name", ""))
	var s: Squad = world.form_squad(command.player, command.unit_ids, squad_name)
	world.refresh_all_squad_orders()
	return {"ok": true, "reason": "", "squad_id": s.id, "members": s.member_ids.size()}


func _do_disband_squad(command: Command) -> Dictionary:
	var sid: int = int(command.params.get("squad_id", command.target_id))
	var s: Squad = world.get_squad(sid)
	if s == null:
		return {"ok": false, "reason": "no squad", "squad_id": sid}
	if s.owner != command.player:
		return {"ok": false, "reason": "not your squad", "squad_id": sid}
	# Участники остаются соло; их текущие приказы не меняются (только squad_id = 0).
	var member_ids: Array[int] = []
	for raw: Variant in s.member_ids:
		member_ids.append(int(raw))
	for uid: int in member_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u != null:
			u.squad_id = 0
	world.squads.erase(sid)
	world.refresh_all_squad_orders()
	return {"ok": true, "reason": "", "squad_id": sid, "members": member_ids.size()}


## SQUAD_MOVE / SQUAD_ATTACK_MOVE: все живые участники получают приказ через общий
## путь _do_move_kind (как selection-приказ). Отряд остаётся; порядок не меняется.
func _do_squad_move(command: Command, order_kind: String) -> Dictionary:
	var sid: int = int(command.params.get("squad_id", command.target_id))
	var s: Squad = world.get_squad(sid)
	if s == null:
		return {"ok": false, "reason": "no squad", "squad_id": sid}
	if s.owner != command.player:
		return {"ok": false, "reason": "not your squad", "squad_id": sid}
	var sector: Sector = world.get_sector(s.sector_id)
	var cell: Vector2i = command.target_cell
	var c: SectorCell = sector.cell_at_vec(cell) if sector != null else null
	if c == null or not c.passable or c.entry_blocked:
		return {"ok": false, "reason": "bad target cell", "squad_id": sid}
	var members: Array[Unit] = world.squad_members(s)
	if members.is_empty():
		return {"ok": false, "reason": "empty squad", "squad_id": sid}
	var sub: Command = Command.new()
	sub.type = command.type
	sub.player = command.player
	for u: Unit in members:
		sub.unit_ids.append(u.id)
	sub.target_cell = cell
	sub.params["append"] = bool(command.params.get("append", false))
	var res: Dictionary = _do_move_kind(sub, order_kind)
	res["squad_id"] = sid
	if bool(res.get("ok", false)):
		world.refresh_all_squad_orders()
	return res


## SQUAD_ATTACK: target_unit_id > 0 — бой с конкретным врагом (все участники ORDER_ATTACK);
## иначе — ближайший враг в клетке/рядом с cell, а если его нет — attack-move к клетке.
func _do_squad_attack(command: Command) -> Dictionary:
	var sid: int = int(command.params.get("squad_id", command.target_id))
	var s: Squad = world.get_squad(sid)
	if s == null:
		return {"ok": false, "reason": "no squad", "squad_id": sid}
	if s.owner != command.player:
		return {"ok": false, "reason": "not your squad", "squad_id": sid}
	var members: Array[Unit] = world.squad_members(s)
	if members.is_empty():
		return {"ok": false, "reason": "empty squad", "squad_id": sid}
	var target_id: int = int(command.params.get("target_unit_id", command.target_id))
	var target: Unit = null
	if target_id > 0:
		target = world.units.get(target_id, null) as Unit
		if target == null or target.is_dead():
			return {"ok": false, "reason": "no target", "squad_id": sid}
		if target.owner == command.player:
			return {"ok": false, "reason": "not an enemy", "squad_id": sid}
		if target.sector_id != members[0].sector_id:
			return {"ok": false, "reason": "different sector", "squad_id": sid}
	else:
		# Клетка: ищем ближайшего врага в радиусе 1 от неё (в том же секторе).
		var cell: Vector2i = command.target_cell
		if cell.x < 0 or cell.y < 0:
			return {"ok": false, "reason": "no target", "squad_id": sid}
		var best_d: int = 1 << 30
		var ids: Array = world.units.keys()
		ids.sort()
		for key: Variant in ids:
			var other: Unit = world.units[key] as Unit
			if other == null or other.is_dead() or other.owner == command.player or other.sector_id != s.sector_id:
				continue
			var d: int = _chebyshev(other.cell, cell)
			if d <= 1 and d < best_d:
				best_d = d
				target = other
		if target == null:
			# Врагов у клетки нет — идём туда в режиме атака-марша.
			var sub_move: Command = Command.new()
			sub_move.type = Command.SQUAD_ATTACK_MOVE
			sub_move.player = command.player
			sub_move.target_cell = cell
			sub_move.params["squad_id"] = sid
			return _do_squad_move(sub_move, Unit.ORDER_ATTACK_MOVE)
	var sub: Command = Command.new()
	sub.type = Command.ATTACK
	sub.player = command.player
	sub.target_id = target.id
	for u: Unit in members:
		sub.unit_ids.append(u.id)
	var res: Dictionary = _do_attack(sub)
	res["squad_id"] = sid
	if bool(res.get("ok", false)):
		world.refresh_all_squad_orders()
	return res


func _do_squad_stop(command: Command) -> Dictionary:
	var sid: int = int(command.params.get("squad_id", command.target_id))
	var s: Squad = world.get_squad(sid)
	if s == null:
		return {"ok": false, "reason": "no squad", "squad_id": sid}
	if s.owner != command.player:
		return {"ok": false, "reason": "not your squad", "squad_id": sid}
	var stopped: int = 0
	var stop_ids: Array[int] = []
	for u: Unit in world.squad_members(s):
		u.clear_orders()
		stop_ids.append(u.id)
		stopped += 1
	# v16: SQUAD_STOP в бою — отступление: весь отряд выходит из дуэли.
	world.withdraw_units_from_duels(stop_ids)
	world.refresh_all_squad_orders()
	return {"ok": true, "reason": "", "squad_id": sid, "stopped": stopped}


func _do_squad_hold(command: Command) -> Dictionary:
	var sid: int = int(command.params.get("squad_id", command.target_id))
	var s: Squad = world.get_squad(sid)
	if s == null:
		return {"ok": false, "reason": "no squad", "squad_id": sid}
	if s.owner != command.player:
		return {"ok": false, "reason": "not your squad", "squad_id": sid}
	var held: int = 0
	for u: Unit in world.squad_members(s):
		u.clear_orders()
		u.order_kind = Unit.ORDER_HOLD
		u.order_cell = u.cell
		held += 1
	world.refresh_all_squad_orders()
	return {"ok": true, "reason": "", "squad_id": sid, "held": held}


# ---------------------------------------------------------------- Этап 3: общий темп игры

## Пауза и скорость x1 / x2 / x4. Меняет ОБЩИЕ часы мира (world.clock), поэтому
## команда от любого игрока действует на всех (раздел 2.11). Владелец юнитов не нужен.
func _do_time(command: Command) -> Dictionary:
	var clock: GameClock = world.clock
	if clock == null:
		return {"ok": false, "reason": "no clock"}
	var action: String = String(command.params.get("action", ""))
	if action == Command.TIME_PAUSE:
		clock.set_paused(true)
	elif action == Command.TIME_RESUME:
		clock.set_paused(false)
	elif action == Command.TIME_TOGGLE_PAUSE:
		clock.toggle_pause()
	elif action == Command.TIME_SET_SPEED:
		clock.set_speed(float(command.params.get("speed", 1.0)))
		# Осознанная (кнопкой) смена скорости снимает паузу — как в HOI.
		clock.set_paused(false)
	elif action == Command.TIME_SPEED_UP:
		clock.speed_up()
	elif action == Command.TIME_SPEED_DOWN:
		clock.speed_down()
	else:
		return {"ok": false, "reason": "unknown time action: " + action}
	return {"ok": true, "reason": "", "speed": clock.speed, "paused": clock.paused}


# ---------------------------------------------------------------- Этап 4: движение и приказы

## Этап 4: приказ движения. shift = params["append"] — Shift+действие: не заменять
## текущий приказ, а поставить в очередь юнита (см. MovementSystem._take_queued_order).
func _do_move(command: Command) -> Dictionary:
	return _do_move_kind(command, Unit.ORDER_MOVE)


## Атака-марш (A + ЛКМ): юнит идёт в точку и атакует встреченных врагов (этап 5).
func _do_attack_move(command: Command) -> Dictionary:
	return _do_move_kind(command, Unit.ORDER_ATTACK_MOVE)


func _do_move_kind(command: Command, order_kind: String) -> Dictionary:
	var append: bool = bool(command.params.get("append", false))
	var moved: int = 0
	var queued: int = 0
	var failed: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if append and not u.is_idle():
			u.order_queue.append({"kind": order_kind, "x": command.target_cell.x, "y": command.target_cell.y})
			queued += 1
			continue
		# v16: новый MOVE — отступление из дуэли (STOP/MOVE снимают юнита с боя).
		if order_kind == Unit.ORDER_MOVE:
			world.withdraw_units_from_duels([uid])
		# Новый приказ движения отменяет прежнюю работу, патруль и очередь.
		u.cancel_auto_order_for_player_order()
		u.clear_work_order()
		u.patrol_points.clear()
		u.patrol_index = 0
		u.order_queue.clear()
		u.order_kind = order_kind
		u.order_cell = command.target_cell
		if sim.movement.issue_move(world, u, command.target_cell):
			moved += 1
		else:
			u.order_kind = Unit.ORDER_NONE
			u.order_cell = Vector2i(-1, -1)
			failed += 1
	if moved == 0 and queued == 0:
		return {"ok": false, "reason": "unreachable", "moved": 0, "failed": failed}
	return {"ok": true, "reason": "", "moved": moved, "queued": queued, "failed": failed}


## H (Hold Position): юнит стоит на месте.
func _do_hold_position(command: Command) -> Dictionary:
	var append: bool = bool(command.params.get("append", false))
	var held: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if append and not u.is_idle():
			u.order_queue.append({"kind": Unit.ORDER_HOLD, "x": u.cell.x, "y": u.cell.y})
			continue
		u.clear_orders()
		u.order_kind = Unit.ORDER_HOLD
		u.order_cell = u.cell
		held += 1
	return {"ok": true, "reason": "", "held": held}


func _do_stop(command: Command) -> Dictionary:
	for uid: int in command.unit_ids:
		(world.units[uid] as Unit).clear_orders()
	# v16: STOP = отступить/выйти из боя (юнит убирается из ростера дуэли).
	world.withdraw_units_from_duels(command.unit_ids)
	return {"ok": true, "reason": "", "stopped": command.unit_ids.size()}


## ATTACK: атаковать конкретного врага (юнита другого игрока). Бой — минимальный (CombatSystem).
func _do_attack(command: Command) -> Dictionary:
	var target: Unit = world.units.get(command.target_id, null) as Unit
	if target == null:
		return {"ok": false, "reason": "no target"}
	if target.owner == command.player:
		return {"ok": false, "reason": "not an enemy"}
	var started: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u == null or u.owner != command.player:
			continue
		if u.sector_id != target.sector_id:
			# Этап G: атака из соседнего сектора возможна, только если цель уже в мировой ближней досягаемости.
			var cur_sec: Sector = world.get_sector(u.sector_id)
			if cur_sec == null or not cur_sec.neighbors.has(target.sector_id):
				continue
			var gd: int = WorldCoords.axial_distance(world.planet, u.sector_id, u.cell, target.sector_id, target.cell)
			if gd > maxi(1, int(ceil(float(data.combat_cfg().get("range_melee", 1.0))))):
				continue
			u.clear_work_order()
			u.order_kind = Unit.ORDER_ATTACK
			u.order_task_id = target.id
			u.order_cell = target.cell
			started += 1
			continue
		u.clear_work_order()
		u.order_kind = Unit.ORDER_ATTACK
		u.order_task_id = target.id
		u.order_cell = target.cell
		if _chebyshev(u.cell, target.cell) > 1:
			sim.movement.issue_move(world, u, target.cell)
		started += 1
	if started == 0:
		return {"ok": false, "reason": "no attacker in sector"}
	return {"ok": true, "reason": "", "attackers": started}


func _do_patrol(command: Command) -> Dictionary:
	var points: Array[Vector2i] = []
	for p: Variant in (command.params.get("points", []) as Array):
		var arr: Array = p as Array
		if arr.size() >= 2:
			points.append(Vector2i(int(arr[0]), int(arr[1])))
	if points.size() < 2:
		return {"ok": false, "reason": "patrol needs 2+ points"}
	var started: int = 0
	var failed: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		u.clear_work_order()
		u.patrol_points = points.duplicate()
		u.patrol_index = -1
		if sim.movement.issue_move(world, u, u.patrol_points[0]):
			u.patrol_index = 0
			started += 1
		else:
			var ok_any: bool = false
			for i: int in range(1, points.size()):
				if sim.movement.issue_move(world, u, points[i]):
					u.patrol_index = i
					ok_any = true
					break
			if ok_any:
				started += 1
			else:
				u.patrol_points.clear()
				failed += 1
	if started == 0:
		return {"ok": false, "reason": "unreachable", "started": 0, "failed": failed}
	return {"ok": true, "reason": "", "started": started, "failed": failed}


# ---------------------------------------------------------------- Этап 2/5: добыча

func _do_hunt(command: Command) -> Dictionary:
	var assigned: int = 0
	var failed: int = 0
	var reason: String = ""
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		var err: String = _assign_hunt(u, command.target_cell)
		if err == "":
			assigned += 1
		else:
			failed += 1
			if reason == "":
				reason = err
	if assigned == 0:
		return {"ok": false, "reason": reason if reason != "" else "cannot hunt", "assigned": 0, "failed": failed}
	return {"ok": true, "reason": "", "assigned": assigned, "failed": failed}


## Назначить колонисту ручную охоту на зайца в клетке. "" — успех, иначе причина.
func _assign_hunt(u: Unit, cell: Vector2i) -> String:
	if u == null or not u.is_colonist():
		return "not colonist"
	if not world.has_tech("hunting", u.owner):
		return "tech required"
	var work_entry: Dictionary = data.work_type_entry("hunting")
	var fail: String = data.requires_failure(work_entry, u.skill_level(data.requires_skill(work_entry)))
	if fail != "":
		return fail
	if world.get_colony(u.colony_id) == null:
		return "no colony"
	if u.carry_amount > 0 or u.hunt_hides_pending > 0:
		return "hands full"
	var target_animal: Dictionary = {}
	var animals_here: Array[Dictionary] = world.animals_at(u.sector_id, cell)
	for a: Dictionary in animals_here:
		if float(a.get("hp", 0.0)) > 0.0:
			target_animal = a
			break
	if target_animal.is_empty():
		return "no animal"
	u.clear_orders()
	u.order_kind = Unit.ORDER_HUNT
	u.order_task_id = int(target_animal.get("id", 0))
	u.order_cell = cell
	u.auto_order = false
	u.patrol_points.clear()
	if maxi(absi(u.cell.x - cell.x), absi(u.cell.y - cell.y)) > 1 and not _send_near(u, cell):
		u.clear_orders()
		return "unreachable"
	# v17: рабочий приказ (охота) выводит из дуэли — как отступление/смена занятия.
	world.withdraw_units_from_duels([u.id])
	return ""


func _do_gather(command: Command) -> Dictionary:
	var sector_cell: Vector2i = command.target_cell
	var assigned: int = 0
	var failed: int = 0
	var reason: String = ""
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		var err: String = _assign_gather(u, sector_cell)
		if err == "":
			assigned += 1
		else:
			failed += 1
			if reason == "":
				reason = err
	if assigned == 0:
		return {"ok": false, "reason": reason if reason != "" else "cannot gather", "assigned": 0, "failed": failed}
	return {"ok": true, "reason": "", "assigned": assigned, "failed": failed}


## Назначить колонисту добычу в клетке. Возвращает "" при успехе, иначе причину отказа.
func _assign_gather(u: Unit, cell: Vector2i) -> String:
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		return "no sector"
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or c.resource == "":
		return "no resource"
	if not world.is_resource_unlocked(c.resource, data, u.owner):
		return "resource locked"
	# Правило уровня 0 (4.3): у ресурса есть requires (mining), уровень 0 не назначается.
	var entry: Dictionary = data.resource_entry(c.resource)
	var fail: String = data.requires_failure(entry, u.skill_level(data.requires_skill(entry)))
	if fail != "":
		return fail
	if world.get_colony(u.colony_id) == null:
		return "no colony"
	# v18: ручной сбор отменяет авто-сон/отдых и старый путь к кровати (приказ игрока важнее).
	u.cancel_auto_order_for_player_order()
	if not _send_near(u, cell):
		return "unreachable"
	u.order_kind = Unit.ORDER_GATHER
	u.order_cell = cell
	u.order_task_id = 0
	u.auto_order = false
	u.patrol_points.clear()
	# v17: рабочий приказ (добыча) выводит из дуэли.
	world.withdraw_units_from_duels([u.id])
	return ""


# ---------------------------------------------------------------- Этап 2/5: колонии и стройка

func _do_build(command: Command) -> Dictionary:
	var colony_id: int = int(command.params.get("colony_id", 0))
	var colony: Colony = world.get_colony(colony_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var type_id: String = String(command.params.get("type_id", ""))
	var entry: Dictionary = data.building_entry(type_id)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown building"}
	# town_hall (и прочие не-buildable) строится только улучшением, не напрямую.
	if entry.has("buildable") and not bool(entry.get("buildable", true)):
		return {"ok": false, "reason": "not buildable"}
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech, command.player):
		return {"ok": false, "reason": "tech required"}
	# Правило уровня 0: стройка требует навык из requires здания.
	var fail: String = _workers_failure(command.unit_ids, entry)
	if fail != "":
		return {"ok": false, "reason": fail}
	var cell: Vector2i = command.target_cell
	# Многоcелочная проверка: все клетки footprint — в острове/сетке, проходимы, свободны,
	# без живых ресурсов (кроме центра-руды рудника); радиус колонии — по центру.
	var place_reason: String = BuildingFootprint.placement_reason(world, colony, type_id, cell, 0)
	if place_reason != "":
		return {"ok": false, "reason": place_reason}
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	if not colony.pay(cost):
		return {"ok": false, "reason": "not enough resources"}
	var building: Building = world.add_building(colony, type_id, colony.sector_id, cell, float(entry.get("work", 0.0)))
	# Рецепт по умолчанию (например, ферма -> grow_food).
	var default_recipe: String = String(entry.get("default_recipe", ""))
	if default_recipe != "" and building.recipe_id == "":
		building.recipe_id = default_recipe
	var task: WorkTask = world.add_work_task(WorkTask.CONSTRUCT, colony.id, cell, float(entry.get("work", 0.0)), building, colony.sector_id, command.player)
	var roles_booted: bool = _enable_starting_roles_if_idle(colony.owner)
	var assigned: int = _assign_workers(command.unit_ids, task, cell, entry)
	return {"ok": true, "reason": "", "building_id": building.id, "task_id": task.id, "workers": assigned, "roles_booted": roles_booted}


## Улучшение готового здания (warehouse -> town_hall) на той же клетке без смены id.
## Стоимость, работа и целевой тип — из buildings.json: entry["upgrade_to"] -> entry цели.
## Отказы: не свой/не найден, не готов, нет upgrade_to, ратуша уже есть, апгрейд уже идёт,
## не хватает ресурсов. При отказе мир не меняется.
func _do_upgrade_building(command: Command) -> Dictionary:
	var b: Building = world.get_building(int(command.params.get("building_id", command.target_id)))
	if b == null:
		return {"ok": false, "reason": "no building"}
	var colony: Colony = world.get_colony(b.colony_id)
	if colony == null or colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	if not b.complete:
		return {"ok": false, "reason": "not built"}
	var entry: Dictionary = data.building_entry(b.type_id)
	var target_type: String = String(entry.get("upgrade_to", ""))
	if target_type == "":
		return {"ok": false, "reason": "no upgrade"}
	var target_entry: Dictionary = data.building_entry(target_type)
	if target_entry.is_empty():
		return {"ok": false, "reason": "unknown upgrade target"}
	if target_type == "town_hall":
		for other: Building in colony.buildings:
			if other != null and other != b and other.type_id == "town_hall":
				return {"ok": false, "reason": "town_hall exists"}
	for key: Variant in world.work_tasks.keys():
		var tw: WorkTask = world.work_tasks[key] as WorkTask
		if tw != null and tw.kind == WorkTask.UPGRADE_BUILDING and tw.building != null \
				and tw.building.colony_id == colony.id and tw.building.type_id == "warehouse":
			return {"ok": false, "reason": "upgrade in progress"}
	var tech: String = String(target_entry.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech, command.player):
		return {"ok": false, "reason": "tech required"}
	# Строители: те же требования, что у будущей ратуши (construction >= 1).
	var fail: String = _workers_failure(command.unit_ids, target_entry)
	if fail != "":
		return {"ok": false, "reason": fail}
	var cost: Dictionary = target_entry.get("cost", {}) as Dictionary
	if not colony.can_afford(cost):
		return {"ok": false, "reason": "not enough resources"}
	# Многоcелочность: ратуша (6) шире склада (2) — дополнительные клетки должны быть
	# свободны (без юнитов/зданий/жил); старые клетки склада разрешены. Проверяем до оплаты.
	var up_reason: String = BuildingFootprint.upgrade_reason(world, colony, b, target_type)
	if up_reason != "":
		return {"ok": false, "reason": up_reason}
	if not colony.pay(cost):
		return {"ok": false, "reason": "not enough resources"}
	var work_need: float = float(target_entry.get("work", 0.0))
	var task: WorkTask = world.add_work_task(WorkTask.CONSTRUCT, colony.id, b.cell, work_need, b, colony.sector_id, command.player)
	task.kind = WorkTask.UPGRADE_BUILDING
	task.upgrade_to = target_type
	# Резервируем все клетки целевого footprint сразу (доп. клетки больше не занять).
	var sector: Sector = world.get_sector(b.sector_id)
	var old_cells: Array[Vector2i] = BuildingFootprint.building_cells(b)
	var target_size: int = clampi(int(target_entry.get("footprint", 1)), 1, BuildingFootprint.MAX_SIZE)
	var new_cells: Array[Vector2i] = BuildingFootprint.cells(b.cell, target_size, sector)
	if sector != null:
		for old_pos: Vector2i in old_cells:
			if not new_cells.has(old_pos):
				var oc: SectorCell = sector.cell_at_vec(old_pos)
				if oc != null and oc.occupant_id == b.id:
					oc.occupant_id = 0
					oc.occupant_kind = ""
					oc.entry_blocked = false
		for pos: Vector2i in new_cells:
			var c2: SectorCell = sector.cell_at_vec(pos)
			if c2 != null:
				c2.occupant_id = b.id
				c2.occupant_kind = "building"
	b.footprint = target_size
	b.cells = new_cells
	var assigned: int = _assign_workers(command.unit_ids, task, b.cell, target_entry)
	return {"ok": true, "reason": "", "building_id": b.id, "task_id": task.id, "to": target_type, "workers": assigned, "footprint": target_size}


## Если у всех колонистов игрока ещё все приоритеты равны нулю (новая партия), первый заказ
## стройки включает стартовые роли из work_priorities.json → quick_start. Тогда работники
## действительно подключаются сами, как обещает подсказка, а не ждут ручной настройки.
func _enable_starting_roles_if_idle(player_id: int) -> bool:
	var own: Array[Unit] = []
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u != null and u.is_colonist() and u.owner == player_id:
			own.append(u)
	if own.is_empty():
		return false
	for u0: Unit in own:
		for w: Variant in u0.priorities.keys():
			if int(u0.priorities[w]) > 0:
				return false
	own.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	for i: int in range(own.size()):
		var prof: Dictionary = data.work_quick_start_profile(i)
		var pr: Dictionary = prof.get("priorities", {}) as Dictionary
		for wt: Variant in pr.keys():
			own[i].priorities[String(wt)] = int(pr[wt])
	return true


## Этап D: назначить выбранных колонистов на существующую незавершённую стройку.
## Используется умным ПКМ по зданию; оплата не требуется — задача уже создана и оплачена.
func _do_assign_build(command: Command) -> Dictionary:
	var building: Building = world.get_building(int(command.params.get("building_id", command.target_id)))
	if building == null:
		return {"ok": false, "reason": "no building"}
	if building.complete:
		return {"ok": false, "reason": "already built"}
	var task: WorkTask = null
	for key: Variant in world.work_tasks.keys():
		var tw: WorkTask = world.work_tasks[key] as WorkTask
		if tw != null and tw.kind == WorkTask.CONSTRUCT and tw.building == building:
			task = tw
			break
	if task == null:
		return {"ok": false, "reason": "no build task"}
	var entry: Dictionary = data.building_entry(building.type_id)
	var assigned: int = _assign_workers(command.unit_ids, task, task.cell, entry)
	if assigned == 0:
		var why: String = _workers_failure(command.unit_ids, entry)
		return {"ok": false, "reason": why if why != "" else "no suitable worker"}
	return {"ok": true, "reason": "", "building_id": building.id, "task_id": task.id, "workers": assigned}


func _do_upgrade_colony(command: Command) -> Dictionary:
	var colony_id: int = int(command.params.get("colony_id", 0))
	var colony: Colony = world.get_colony(colony_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var next_entry: Dictionary = colony.next_stage_entry(data)
	if next_entry.is_empty():
		return {"ok": false, "reason": "max stage"}
	for key: Variant in world.work_tasks.keys():
		var t: WorkTask = world.work_tasks[key]
		if t.kind == WorkTask.UPGRADE and t.colony_id == colony.id:
			return {"ok": false, "reason": "upgrade in progress"}
	var work_req: Dictionary = _build_requires()
	var fail: String = _workers_failure(command.unit_ids, {"requires": work_req})
	if fail != "":
		return {"ok": false, "reason": fail}
	var cost: Dictionary = next_entry.get("cost", {}) as Dictionary
	if not colony.pay(cost):
		return {"ok": false, "reason": "not enough resources"}
	var task: WorkTask = world.add_work_task(WorkTask.UPGRADE, colony.id, colony.cell, float(next_entry.get("work", 0.0)), null, colony.sector_id, command.player)
	var assigned: int = _assign_workers(command.unit_ids, task, colony.cell, {"requires": work_req})
	return {"ok": true, "reason": "", "task_id": task.id, "workers": assigned}


func _do_found_colony(command: Command) -> Dictionary:
	var cell: Vector2i = command.target_cell
	if command.unit_ids.is_empty():
		return {"ok": false, "reason": "no colonist"}
	var founder: Unit = world.units[command.unit_ids[0]]
	if not founder.is_colonist():
		return {"ok": false, "reason": "not a colonist"}
	var sector: Sector = world.get_sector(founder.sector_id)
	if sector == null:
		return {"ok": false, "reason": "no sector"}
	var c: SectorCell = sector.cell_at_vec(cell)
	if c == null or not c.passable:
		return {"ok": false, "reason": "bad cell"}
	if founder.cell != cell:
		return {"ok": false, "reason": "colonist must stand on the cell"}
	var found_cfg: Dictionary = data.colony_cfg("found", {}) as Dictionary
	# Этап 6: поле found.min_distance удалено; сектор держит одно поселение (colony_in_sector),
	# поэтому FOUND_COLONY разрешает основание только в секторе без другого поселения.
	if world.colony_in_sector(founder.sector_id) != null:
		return {"ok": false, "reason": "sector_occupied"}
	var parent: Colony = world.get_colony(founder.colony_id)
	if parent == null:
		return {"ok": false, "reason": "founder has no colony"}
	if not parent.pay(found_cfg.get("cost", {}) as Dictionary):
		return {"ok": false, "reason": "not enough resources"}
	var task: WorkTask = world.add_work_task(WorkTask.FOUND, parent.id, cell, float(found_cfg.get("work", 0.0)), null, founder.sector_id, command.player)
	var work_req: Dictionary = _build_requires()
	var assigned: int = _assign_workers(command.unit_ids, task, cell, {"requires": work_req})
	return {"ok": true, "reason": "", "task_id": task.id, "workers": assigned}


## Требование к рабочему на стройке (colony.json -> build.requires).
func _build_requires() -> Dictionary:
	var cfg: Dictionary = data.colony_cfg("build", {}) as Dictionary
	if cfg.is_empty():
		return {}
	var r: Variant = cfg.get("requires", null)
	if r is Dictionary:
		return r as Dictionary
	return {}


## Причина отказа по правилу уровня 0 для списка работников и записи с requires.
## "" — можно назначать (или работников нет вовсе — задача просто ждёт исполнителя).
func _workers_failure(unit_ids: Array[int], entry: Dictionary) -> String:
	if unit_ids.is_empty():
		return ""
	var skill: String = data.requires_skill(entry)
	if skill == "":
		return ""
	for uid: int in unit_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u == null:
			continue
		var fail: String = data.requires_failure(entry, u.skill_level(skill))
		if fail == "":
			return ""
	# Ни один из назначенных не подходит — отказ с причиной по правилу уровня 0.
	var first: Unit = world.units.get(unit_ids[0], null) as Unit
	var level: int = first.skill_level(skill) if first != null else 0
	return data.requires_failure(entry, level)


## Подключить перечисленных юнитов к задаче: приказ ORDER_BUILD и путь к месту работы.
## Возвращает число назначенных. Юниты с недостаточным навыком пропускаются.
func _assign_workers(unit_ids: Array[int], task: WorkTask, work_cell: Vector2i, entry: Dictionary = {}) -> int:
	var assigned: int = 0
	var assigned_ids: Array[int] = []
	var skill: String = data.requires_skill(entry)
	for uid: int in unit_ids:
		if not world.units.has(uid):
			continue
		var u: Unit = world.units[uid]
		if u.sector_id != task.sector_id:
			continue
		if skill != "":
			if data.requires_failure(entry, u.skill_level(skill)) != "":
				continue
		u.cancel_auto_order_for_player_order()
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_BUILD
		u.order_task_id = task.id
		u.order_cell = work_cell
		_send_near(u, work_cell)
		assigned += 1
		assigned_ids.append(u.id)
	# v17: BUILD/ASSIGN_BUILD/UPGRADE — рабочий приказ, выводит назначенных из дуэли
	# (отряд при этом остаётся; auto-squad не срабатывает: ORDER_BUILD не входит в ""/"hold").
	if not assigned_ids.is_empty():
		world.withdraw_units_from_duels(assigned_ids)
	return assigned


# ---------------------------------------------------------------- Этап 5: обучение (TEACH)

## TEACH: учитель (unit_ids[0]) учит ученика (target_id) навыку skill.
## Проверки: учитель уровня >= min_teacher_level (3), одно поселение,
## разница уровней >= min_level_gap (2), навык ниже максимума.
func _do_teach(command: Command) -> Dictionary:
	var teacher: Unit = world.units.get(command.unit_ids[0], null) as Unit
	var student: Unit = world.units.get(command.target_id, null) as Unit
	if teacher == null or student == null:
		return {"ok": false, "reason": "no such colonist"}
	if teacher.id == student.id:
		return {"ok": false, "reason": "cannot teach self"}
	var teaching: Dictionary = data.needs_cfg("teaching")
	var min_teacher: int = int(teaching.get("min_teacher_level", 3))
	var min_gap: int = int(teaching.get("min_level_gap", 2))
	var skill: String = String(command.params.get("skill", ""))
	if skill == "":
		skill = _pick_teaching_skill(teacher, student, min_gap)
	elif data.skill_entry(skill).is_empty():
		return {"ok": false, "reason": "unknown skill: " + skill}
	if skill == "":
		return {"ok": false, "reason": "level_gap_too_small"}
	var tl: int = teacher.skill_level(skill)
	var sl: int = student.skill_level(skill)
	if tl < min_teacher:
		return {"ok": false, "reason": "teacher_too_low: %d < %d" % [tl, min_teacher]}
	if tl - sl < min_gap:
		return {"ok": false, "reason": "level_gap_too_small: %d - %d < %d" % [tl, sl, min_gap]}
	if not _same_settlement(teacher, student):
		return {"ok": false, "reason": "not_same_settlement"}
	if sl >= data.skill_max_level(skill):
		return {"ok": false, "reason": "max_level"}
	teacher.cancel_auto_order_for_player_order()
	teacher.clear_work_order()
	teacher.order_kind = Unit.ORDER_TEACH
	teacher.order_task_id = student.id
	teacher.order_skill = skill
	teacher.order_cell = student.cell
	if _chebyshev(teacher.cell, student.cell) > 1:
		_send_near(teacher, student.cell)
	return {"ok": true, "reason": "", "skill": skill, "teacher": teacher.id, "student": student.id}


## Навык для обучения по умолчанию: самый высокий у учителя, где разница уровней
## не меньше min_gap (детерминированный выбор: по уровню вниз, затем по id навыка).
func _pick_teaching_skill(teacher: Unit, student: Unit, min_gap: int) -> String:
	var best: String = ""
	var best_level: int = -1
	var ids: Array = teacher.skills.keys()
	ids.sort()
	for key: Variant in ids:
		var sid: String = String(key)
		var tl: int = teacher.skill_level(sid)
		if tl - student.skill_level(sid) < min_gap:
			continue
		if tl > best_level:
			best = sid
			best_level = tl
	return best


func _same_settlement(a: Unit, b: Unit) -> bool:
	if a.sector_id != b.sector_id:
		return false
	if a.colony_id > 0 and a.colony_id == b.colony_id:
		return true
	return a.colony_id == 0 and b.colony_id == 0


# ---------------------------------------------------------------- Этап 5: экипировка

func _do_equip_item(command: Command) -> Dictionary:
	var u: Unit = world.units.get(command.unit_ids[0], null) as Unit
	if u == null:
		return {"ok": false, "reason": "no such colonist"}
	var item_id: String = String(command.params.get("item_id", ""))
	var entry: Dictionary = data.item_entry(item_id)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown item: " + item_id}
	if u.in_combat:
		return {"ok": false, "reason": "in_combat"}
	var slot: String = String(entry.get("slot", ""))
	if not Unit.EQUIP_SLOTS.has(slot):
		return {"ok": false, "reason": "unknown slot: " + slot}
	if u.item_in_slot(slot) != "":
		return {"ok": false, "reason": "slot_occupied: " + slot}
	var fail: String = data.requires_failure(entry, u.skill_level(data.requires_skill(entry)))
	if fail != "":
		return {"ok": false, "reason": fail}
	if world.player_stock_of(u.owner, item_id) + 1e-6 < 1.0:
		return {"ok": false, "reason": "no item"}
	world.player_pay(u.owner, {item_id: 1.0})
	u.equipment[slot] = item_id
	return {"ok": true, "reason": "", "slot": slot, "item_id": item_id}


func _do_unequip_item(command: Command) -> Dictionary:
	var u: Unit = world.units.get(command.unit_ids[0], null) as Unit
	if u == null:
		return {"ok": false, "reason": "no such colonist"}
	if u.in_combat:
		return {"ok": false, "reason": "in_combat"}
	var slot: String = String(command.params.get("slot", ""))
	if not Unit.EQUIP_SLOTS.has(slot):
		return {"ok": false, "reason": "unknown slot: " + slot}
	var item_id: String = u.item_in_slot(slot)
	if item_id == "":
		return {"ok": false, "reason": "no item"}
	u.equipment[slot] = ""
	_stock_item(u.owner, item_id)
	return {"ok": true, "reason": "", "slot": slot, "item_id": item_id}


## Положить предмет на склад игрока (первый склад по id). Если склада нет — на клетку юнита.
func _stock_item(player_id: int, item_id: String) -> void:
	var piles: Array[Stockpile] = world.stockpiles_of(player_id)
	if piles.is_empty():
		return
	piles[0].add_stock(item_id, 1.0)


# ---------------------------------------------------------------- Этап 5: рецепт здания

func _do_set_recipe(command: Command) -> Dictionary:
	var building: Building = world.get_building(int(command.params.get("building_id", command.target_id)))
	if building == null:
		return {"ok": false, "reason": "unknown building"}
	var colony: Colony = world.get_colony(building.colony_id)
	if colony == null or colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	if not building.complete:
		return {"ok": false, "reason": "not built"}
	var recipe_id: String = String(command.params.get("recipe_id", ""))
	if recipe_id == "":
		building.recipe_id = ""
		building.idle_reason = "no recipe"
		building.recipe_progress = 0.0
		return {"ok": true, "reason": "", "recipe_id": ""}
	var entry: Dictionary = data.recipe_entry(recipe_id)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown recipe: " + recipe_id}
	if String(entry.get("building", "")) != building.type_id:
		return {"ok": false, "reason": "recipe_not_for_building"}
	var tech: String = String(entry.get("requires_tech", ""))
	if tech != "" and not world.has_tech(tech, command.player):
		return {"ok": false, "reason": "tech_required: " + tech}
	var fail: String = _workers_failure(command.unit_ids, entry)
	if fail != "":
		return {"ok": false, "reason": fail}
	if building.recipe_id != recipe_id:
		building.recipe_id = recipe_id
		building.recipe_progress = 0.0
	building.idle_reason = ""
	var assigned: int = _assign_producers(command.unit_ids, building, entry)
	return {"ok": true, "reason": "", "recipe_id": recipe_id, "workers": assigned}


## Назначить работников на производство в здании (ORDER_PRODUCE, order_task_id = building.id).
func _assign_producers(unit_ids: Array[int], building: Building, entry: Dictionary) -> int:
	var assigned: int = 0
	var req: Dictionary = {"requires": _work_entry_requires(building)}
	var skill: String = data.requires_skill(req)
	for uid: int in unit_ids:
		if not world.units.has(uid):
			continue
		var u: Unit = world.units[uid]
		if u.sector_id != building.sector_id:
			continue
		if skill != "" and data.requires_failure(req, u.skill_level(skill)) != "":
			continue
		if data.requires_failure(entry, u.skill_level(data.requires_skill(entry))) != "":
			continue
		u.clear_work_order()
		u.patrol_points.clear()
		u.order_kind = Unit.ORDER_PRODUCE
		u.order_task_id = building.id
		u.order_cell = building.cell
		_send_near(u, building.cell)
		assigned += 1
	return assigned


## Требование к работнику здания: requires рецепта или work_requires здания.
func _work_entry_requires(building: Building) -> Dictionary:
	var wr: Dictionary = data.building_work_requires(building.type_id)
	if not wr.is_empty():
		return wr
	return data.building_entry(building.type_id).get("requires", {}) as Dictionary


# ---------------------------------------------------------------- Этап 5: разовые задания

## ODD_JOB: разовое задание без требования навыка (needs.json odd_jobs).
## Даёт опыт в навыке задания, пока уровень ниже odd_jobs[job].max_level.
func _do_odd_job(command: Command) -> Dictionary:
	var job_id: String = String(command.params.get("job_id", ""))
	var jobs: Dictionary = data.needs_cfg("odd_jobs")
	var entry: Dictionary = jobs.get(job_id, {}) as Dictionary
	if entry.is_empty():
		return {"ok": false, "reason": "unknown job: " + job_id}
	var skill: String = String(entry.get("skill", ""))
	var max_level: int = int(entry.get("max_level", 1))
	var started: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if u.skill_level(skill) >= max_level:
			continue
		u.clear_work_order()
		u.order_kind = Unit.ORDER_ODD_JOB
		u.order_job = job_id
		u.order_skill = skill
		started += 1
	if started == 0:
		return {"ok": false, "reason": "odd_job_full: %s >= %d" % [skill, max_level]}
	return {"ok": true, "reason": "", "assigned": started, "job_id": job_id}


# ---------------------------------------------------------------- Этап 5: исследования

## Материальная стоимость технологии: cost из tech_tree.json БЕЗ legacy-ключа "research".
## (Очки исследований больше не требуются; если в старых данных остался "research" — игнорируем.)
func _research_material_cost(entry: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var raw: Dictionary = entry.get("cost", {}) as Dictionary
	for key: Variant in raw.keys():
		var rid: String = String(key)
		if rid == "research":
			continue
		var amount: float = float(raw[key])
		if amount > 0.0:
			out[rid] = amount
	return out


## Вернуть материалы на склад игрока (первый склад по id — как player_pay, только обратно).
func _refund_research_cost(player_id: int, cost: Dictionary) -> Dictionary:
	var refunded: Dictionary = {}
	if cost.is_empty():
		return refunded
	var piles: Array[Stockpile] = world.stockpiles_of(player_id)
	if piles.is_empty():
		return refunded
	for key: Variant in cost.keys():
		var rid: String = String(key)
		var back: float = float(cost[key])
		if back <= 0.0:
			continue
		piles[0].add_stock(rid, back)
		refunded[rid] = back
	return refunded


## START_RESEARCH: добавить технологию в конец очереди исследований (WC3-style).
## Проверки: технология есть, не изучена, не в очереди, requires изучены, хватает материалов.
## Стоимость (материалы, БЕЗ research) списывается сразу при постановке в очередь.
## Первая в очереди становится активной; вторая и далее ждут. START_RESEARCH больше НЕ
## отклоняется из-за уже идущего исследования.
func _do_start_research(command: Command) -> Dictionary:
	var tech_id: String = String(command.params.get("tech_id", ""))
	var entry: Dictionary = data.tech_entry(tech_id)
	if entry.is_empty():
		return {"ok": false, "reason": "unknown tech: " + tech_id}
	if world.has_tech(tech_id, command.player):
		return {"ok": false, "reason": "already researched"}
	if world.is_research_queued(command.player, tech_id):
		return {"ok": false, "reason": "already in queue"}
	var requires: Array = entry.get("requires", []) as Array
	for req: Variant in requires:
		if not world.has_tech(String(req), command.player):
			return {"ok": false, "reason": "tech_required: " + String(req)}
	var cost: Dictionary = _research_material_cost(entry)
	if not world.player_can_pay(command.player, cost):
		return {"ok": false, "reason": "not enough resources", "cost": cost.duplicate(true)}
	if not world.player_pay(command.player, cost):
		return {"ok": false, "reason": "not enough resources", "cost": cost.duplicate(true)}
	world.enqueue_research(command.player, tech_id)
	var queue: Array[String] = world.get_research_queue(command.player)
	return {"ok": true, "reason": "", "tech_id": tech_id, "cost": cost.duplicate(true),
		"queue": queue, "active": world.active_research(command.player), "position": queue.size() - 1}


## CANCEL_RESEARCH / REMOVE_RESEARCH: убрать технологию из очереди (активную тоже).
## Материалы стоимости возвращаются полностью (прогресс активной при этом теряется).
## Если убрана активная — следующая в очереди становится активной с прогрессом 0.
func _do_cancel_research(command: Command) -> Dictionary:
	var tech_id: String = String(command.params.get("tech_id", ""))
	var entry: Dictionary = data.tech_entry(tech_id)
	if tech_id == "" or entry.is_empty():
		return {"ok": false, "reason": "unknown tech: " + tech_id}
	if not world.is_research_queued(command.player, tech_id):
		return {"ok": false, "reason": "not in queue", "tech_id": tech_id}
	var was_active: bool = world.active_research(command.player) == tech_id
	var cost: Dictionary = _research_material_cost(entry)
	var refunded: Dictionary = _refund_research_cost(command.player, cost)
	world.remove_research(command.player, tech_id)
	var queue: Array[String] = world.get_research_queue(command.player)
	return {"ok": true, "reason": "", "tech_id": tech_id, "refunded": refunded,
		"was_active": was_active, "queue": queue, "active": world.active_research(command.player)}


## MOVE_RESEARCH: сдвинуть технологию в очереди на delta (-1 выше / +1 ниже).
## Меняет порядок; если активная сменилась — новая активная стартует с прогрессом 0.
func _do_move_research(command: Command) -> Dictionary:
	var tech_id: String = String(command.params.get("tech_id", ""))
	var delta: int = int(command.params.get("delta", 0))
	if command.params.has("direction"):
		var dir: String = String(command.params.get("direction", ""))
		if dir == "up":
			delta = -1
		elif dir == "down":
			delta = 1
	if tech_id == "":
		return {"ok": false, "reason": "unknown tech: " + tech_id}
	var before: Array[String] = world.get_research_queue(command.player)
	if not before.has(tech_id):
		return {"ok": false, "reason": "not in queue", "tech_id": tech_id}
	if not world.move_research(command.player, tech_id, delta):
		return {"ok": false, "reason": "cannot move", "tech_id": tech_id, "queue": before}
	var queue: Array[String] = world.get_research_queue(command.player)
	return {"ok": true, "reason": "", "tech_id": tech_id, "queue": queue,
		"active": world.active_research(command.player), "position": queue.find(tech_id)}


# ---------------------------------------------------------------- Этап 6: глобальная карта

## Основать поселение в пустом секторе: стоимость и дистанция из colony.json -> found.
## min_sector_hops — минимальное расстояние в переходах по графу соседей до своего поселения.
func _do_found_settlement(command: Command) -> Dictionary:
	var sector_id: int = int(command.params.get("sector_id", -1))
	var found_cfg: Dictionary = data.colony_cfg("found", {}) as Dictionary
	var cost: Dictionary = found_cfg.get("cost", {}) as Dictionary
	var min_hops: int = int(found_cfg.get("min_sector_hops", 2))
	var fail: String = world.found_failure(command.player, sector_id, cost, min_hops)
	if fail != "":
		return {"ok": false, "reason": fail}
	var sector: Sector = world.get_sector(sector_id)
	var cell: Vector2i = _settlement_cell(sector)
	if cell.x < 0:
		return {"ok": false, "reason": "no passable cell"}
	# v16: перенос основателя в целевой сектор не должен превышать лимит 200 юнитов владельца.
	for uid_f: int in command.unit_ids:
		var uf: Unit = world.units.get(uid_f, null) as Unit
		if uf != null and uf.is_colonist() and uf.sector_id != sector_id:
			if not world.can_owner_enter_sector(command.player, sector_id, data):
				return {"ok": false, "reason": "sector_full"}
			break
	if not world.player_pay(command.player, cost):
		return {"ok": false, "reason": "not enough resources"}
	var colony: Colony = world.create_colony(command.player, sector_id, cell)
	var fert_cfg: Dictionary = data.colony_cfg("fertility", {}) as Dictionary
	colony.fertility = float(fert_cfg.get("f_start", 0.5))
	colony.population = int(found_cfg.get("population", 1))
	sector.owner = command.player
	# Поселенец-основатель, если отряд передан (unit_ids может быть пустым).
	# Этап 3: перенос основателя в новую клетку меняет занятость обеих клеток —
	# старую в прежнем секторе освобождаем, новую занимаем (иначе клетка-призрак
	# остаётся занятой, а основатель стоит на «ничьей» клетке).
	for uid: int in command.unit_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u != null and u.is_colonist():
			_move_unit_to_cell(world, u, sector_id, cell)
			u.colony_id = colony.id
			u.clear_orders()
			break
	return {"ok": true, "reason": "", "colony_id": colony.id, "sector_id": sector_id}


## Детерминированная клетка поселения в секторе: первая свободная проходимая вокруг центра.
func _settlement_cell(sector: Sector) -> Vector2i:
	var center: Vector2i = Vector2i(sector.width / 2, sector.height / 2)
	for r: int in range(0, maxi(sector.width, sector.height)):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c: SectorCell = sector.cell_at(center.x + dx, center.y + dy)
				if c != null and c.passable and c.is_free():
					return Vector2i(c.x, c.y)
	return Vector2i(-1, -1)


## Уничтожить своё поселение: колонисты становятся бездомными (colony_id = 0),
## постройки и задачи снимаются, предметы на клетках остаются, сектор свободен.
func _do_destroy_settlement(command: Command) -> Dictionary:
	var colony: Colony = world.get_colony(command.target_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var colony_id: int = colony.id
	# Колонисты колонии — бездомные.
	var uids: Array = world.units.keys()
	uids.sort()
	for key: Variant in uids:
		var u: Unit = world.units[key] as Unit
		if u == null or u.colony_id != colony_id:
			continue
		u.colony_id = 0
		u.clear_orders()
	# Задачи колонии снимаются.
	var tids: Array = world.work_tasks.keys()
	tids.sort()
	for key: Variant in tids:
		var task: WorkTask = world.work_tasks[key] as WorkTask
		if task != null and task.colony_id == colony_id:
			world.remove_task(task.id)
	# Постройки освобождают клетки.
	for b: Building in colony.buildings:
		var bs: Sector = world.get_sector(b.sector_id)
		if bs != null:
			var bc: SectorCell = bs.cell_at_vec(b.cell)
			if bc != null and bc.occupant_id == b.id:
				bc.occupant_id = 0
				bc.occupant_kind = ""
		world.buildings.erase(b.id)
	colony.buildings.clear()
	world.stockpiles.erase(colony.stockpile_id)
	world.colonies.erase(colony_id)
	var sector: Sector = world.get_sector(colony.sector_id)
	if sector != null:
		sector.owner = 0
	return {"ok": true, "reason": "", "colony_id": colony_id}


## Переименовать поселение (только отображаемое имя; в state_hash не входит).
func _do_rename_settlement(command: Command) -> Dictionary:
	var colony: Colony = world.get_colony(command.target_id)
	if colony == null:
		return {"ok": false, "reason": "no colony"}
	if colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var raw: String = String(command.params.get("name", "")).strip_edges()
	var max_len: int = int(data.settlement_cfg("rename").get("max_length", 28))
	if raw == "":
		return {"ok": false, "reason": "empty name"}
	colony.name = raw.substr(0, max_len)
	return {"ok": true, "reason": "", "name": colony.name}


## Защитники поселения: колонисты владельца в секторе с боевым навыком выше 0
## (навыки — settlement_actions.json -> loot.defence_skills). Обычные юниты без боевых
## навыков защитниками не считаются.
func defenders_in_sector(sector_id: int, owner_id: int) -> Array[Unit]:
	var out: Array[Unit] = []
	var raw: Variant = data.settlement_cfg("loot").get("defence_skills", ["melee", "shooting"])
	var skills: Array = raw as Array if raw is Array else ["melee", "shooting"]
	for u: Unit in world.units_in_sector(sector_id, owner_id):
		if u == null or not u.is_colonist():
			continue
		for sk: Variant in skills:
			if u.skill_level(String(sk)) > 0:
				out.append(u)
				break
	return out


## Разграбить чужое поселение: отказ при живых защитниках и в кулдауне;
## иначе доля loot_share (settlement_actions.json) ресурсов уходит игроку, кулдаун в днях.
func _do_loot_settlement(command: Command) -> Dictionary:
	var target: Colony = world.get_colony(command.target_id)
	if target == null:
		return {"ok": false, "reason": "no colony"}
	if target.owner == command.player:
		return {"ok": false, "reason": "own settlement"}
	var loot: Dictionary = data.settlement_cfg("loot")
	var share: float = clampf(float(loot.get("share", 0.2)), 0.0, 1.0)
	if bool(loot.get("requires_unprotected", true)) and not defenders_in_sector(target.sector_id, target.owner).is_empty():
		return {"ok": false, "reason": "defenders_alive"}
	if world.loot_blocked(target.id):
		return {"ok": false, "reason": "loot_cooldown"}
	var piles: Array[Stockpile] = world.stockpiles_of(command.player)
	if piles.is_empty():
		return {"ok": false, "reason": "no stockpile"}
	var looted: Dictionary = {}
	var res_ids: Array = target.stock.keys()
	res_ids.sort()
	for key: Variant in res_ids:
		var res_id: String = String(key)
		var amount: float = float(target.stock[key]) * share
		if amount <= 0.0:
			continue
		target.stock[res_id] = maxf(float(target.stock[key]) - amount, 0.0)
		piles[0].add_stock(res_id, amount)
		looted[res_id] = amount
	var days: float = float(loot.get("cooldown_days", 0.0))
	world.set_loot_cooldown(target.id, world.tick + int(round(days * float(data.ticks_per_day()))))
	return {"ok": true, "reason": "", "colony_id": target.id, "looted": looted}


## Вторжение: отряд игрока в секторе чужого поселения получает приказ атаковать защитников.
## Использует существующий путь ORDER_ATTACK -> CombatSystem. Готовность боя — settlement_actions.json.
func _do_invade_settlement(command: Command) -> Dictionary:
	var target: Colony = world.get_colony(command.target_id)
	if target == null:
		return {"ok": false, "reason": "no colony"}
	if target.owner == command.player:
		return {"ok": false, "reason": "own settlement"}
	if not bool(data.settlement_cfg("attack").get("ready", true)):
		return {"ok": false, "reason": "combat_not_ready"}
	var defenders: Array[Unit] = world.units_in_sector(target.sector_id, target.owner)
	if defenders.is_empty():
		return {"ok": false, "reason": "no defenders"}
	var attackers: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u == null or u.owner != command.player or u.sector_id != target.sector_id:
			continue
		var nearest: Unit = _nearest_unit(u, defenders)
		if nearest == null:
			continue
		u.clear_work_order()
		u.order_kind = Unit.ORDER_ATTACK
		u.order_task_id = nearest.id
		u.order_cell = nearest.cell
		if _chebyshev(u.cell, nearest.cell) > 1:
			sim.movement.issue_move(world, u, nearest.cell)
		attackers += 1
	if attackers == 0:
		return {"ok": false, "reason": "no attacker in sector"}
	return {"ok": true, "reason": "", "attackers": attackers}


func _nearest_unit(from: Unit, others: Array[Unit]) -> Unit:
	var best: Unit = null
	var best_d: int = 1 << 30
	for o: Unit in others:
		if o == null or o.id == from.id:
			continue
		var d: int = _chebyshev(from.cell, o.cell) * 16 + absi(from.cell.x - o.cell.x)
		if d < best_d:
			best_d = d
			best = o
	return best


## Разведать сектор (заготовка тумана войны): открывает сектор игроку.
func _do_explore(command: Command) -> Dictionary:
	var sector_id: int = int(command.params.get("sector_id", -1))
	if world.get_sector(sector_id) == null:
		return {"ok": false, "reason": "no sector"}
	world.mark_explored(command.player, sector_id)
	return {"ok": true, "reason": "", "sector_id": sector_id}


# ---------------------------------------------------------------- Этап A: приоритеты и расписание

## Колонист-цель команды управления (unit_id из params, иначе target_id, иначе первый unit_ids).
func _command_colonist(command: Command) -> Unit:
	var uid: int = int(command.params.get("unit_id", command.target_id))
	if uid <= 0 and not command.unit_ids.is_empty():
		uid = command.unit_ids[0]
	return world.units.get(uid, null) as Unit


## SET_PRIORITY(unit_id, work_type, value): приоритет вида работы колониста.
## Проверки: владение (not_owner), вид работы из data/work_priorities.json, значение 0..max,
## правило уровня 0: вид работы с requires по навыку нельзя включить при низком навыке
## (причина "skill_too_low: <навык> <есть> < <нужно>"). Отказ всегда с причиной.
func _do_set_priority(command: Command) -> Dictionary:
	var u: Unit = _command_colonist(command)
	if u == null:
		return {"ok": false, "reason": "no such colonist"}
	if u.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var work_type: String = String(command.params.get("work_type", ""))
	if not data.has_work_type(work_type):
		return {"ok": false, "reason": "unknown work type: " + work_type}
	var value: int = int(command.params.get("value", 0))
	if not data.is_valid_priority(value):
		return {"ok": false, "reason": "bad_priority: %d (нужно 0 или %d..%d)" % [value, data.work_priority_min(), data.work_priority_max()]}
	# Правило уровня 0: включить работу, требующую навыка, при слишком низком навыке нельзя.
	# Выключить (0) можно всегда — это снятие ограничения.
	if value > 0:
		var fail: String = data.requires_failure(data.work_type_entry(work_type), u.skill_level(data.requires_skill(data.work_type_entry(work_type))))
		if fail != "":
			return {"ok": false, "reason": fail}
	var changed: bool = u.set_priority(work_type, value)
	# Этап B: изменившиеся приоритеты сразу пересматриваются. Текущее авто-задание
	# снимается (сон/отдых и ручные приказы не трогаем), и ScheduleSystem в этом же
	# тике выбирает работу заново. Повтор того же значения ничего не прерывает.
	var work_kinds: Array[String] = [Unit.ORDER_GATHER, Unit.ORDER_BUILD, Unit.ORDER_PRODUCE, Unit.ORDER_ODD_JOB]
	if changed and u.auto_order and work_kinds.has(u.order_kind):
		u.clear_orders()
	elif changed and u.order_kind == Unit.ORDER_EAT and bool(u.eat_resume.get("auto", false)) \
			and work_kinds.has(String(u.eat_resume.get("kind", ""))):
		# Голодный колонист доест, а после еды возьмётся за работу по новым приоритетам.
		u.eat_resume = {}
	return {"ok": true, "reason": "", "unit_id": u.id, "work_type": work_type, "value": value}


## SET_SCHEDULE(unit_id, day_kind, hour, block): блок расписания в час hour вида дня day_kind.
## Проверки: владение (not_owner), вид дня из data/schedule.json, час в пределах суток,
## блок из списка. v17: обязательного минимума сна нет (min_sleep_hours_per_day=0):
## 0 часов сна/без блока сна разрешены — недосып скажется усталостью (sleep_debt).
func _do_set_schedule(command: Command) -> Dictionary:
	var u: Unit = _command_colonist(command)
	if u == null:
		return {"ok": false, "reason": "no such colonist"}
	if u.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var day_kind: String = String(command.params.get("day_kind", ""))
	if data.day_kind_entry(day_kind).is_empty():
		return {"ok": false, "reason": "unknown day kind: " + day_kind}
	var hours: int = data.schedule_hours_per_day()
	var hour: int = int(command.params.get("hour", -1))
	if hour < 0 or hour >= hours:
		return {"ok": false, "reason": "bad_hour: %d (нужно 0..%d)" % [hour, hours - 1]}
	var block: String = String(command.params.get("block", ""))
	if not data.has_schedule_block(block):
		return {"ok": false, "reason": "unknown block: " + block}
	var current: String = u.schedule_block_at(day_kind, hour)
	if current == "":
		return {"ok": false, "reason": "no schedule data"}
	# Сон не меньше минимума: если меняем sleep на другой блок, считаем часы сна после замены.
	var min_sleep: int = data.min_sleep_hours_per_day()
	if min_sleep > 0 and block != Unit.BLOCK_SLEEP:
		var sleep_after: int = u.sleep_hours(day_kind)
		if current == Unit.BLOCK_SLEEP:
			sleep_after -= 1
		if sleep_after < min_sleep:
			return {"ok": false, "reason": "sleep_below_min: %d < %d" % [sleep_after, min_sleep]}
	u.set_schedule_block(day_kind, hour, block)
	return {"ok": true, "reason": "", "unit_id": u.id, "day_kind": day_kind, "hour": hour, "block": block}


## Этап D: блок недельного графика для конкретного дня недели (0=Пн..days-1).
func _do_set_weekly_block(command: Command) -> Dictionary:
	var u: Unit = _command_colonist(command)
	if u == null:
		return {"ok": false, "reason": "no such colonist"}
	if u.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	var days: int = maxi(1, data.days_per_week())
	var day_index: int = int(command.params.get("week_day", -1))
	if day_index < 0 or day_index >= days:
		return {"ok": false, "reason": "bad_week_day: %d (нужно 0..%d)" % [day_index, days - 1]}
	var hour: int = int(command.params.get("hour", -1))
	if hour < 0 or hour >= data.schedule_hours_per_day():
		return {"ok": false, "reason": "bad_hour: %d (нужно 0..%d)" % [hour, data.schedule_hours_per_day() - 1]}
	var block: String = String(command.params.get("block", ""))
	if not data.has_schedule_block(block):
		return {"ok": false, "reason": "unknown block: " + block}
	var current: String = u.weekly_block_at(day_index, hour, data)
	if current == "":
		return {"ok": false, "reason": "no schedule data"}
	var minimum: int = data.min_sleep_hours_per_day()
	if minimum > 0 and block != Unit.BLOCK_SLEEP and current == Unit.BLOCK_SLEEP:
		var after: int = u.weekly_hours(day_index, Unit.BLOCK_SLEEP, data) - 1
		if after < minimum:
			return {"ok": false, "reason": "sleep_below_min: %d < %d" % [after, minimum]}
	var changed: bool = u.set_weekly_block(day_index, hour, block, data)
	return {"ok": true, "reason": "", "unit_id": u.id, "week_day": day_index, "hour": hour, "block": block, "changed": changed}


## Этап E: отправить колонистов в целевой сектор автоматическим маршрутом через порты.
func _do_travel(command: Command) -> Dictionary:
	var target_sector: int = int(command.params.get("sector_id", -1))
	if world.get_sector(target_sector) == null:
		return {"ok": false, "reason": "unknown sector"}
	var started: int = 0
	var reason: String = ""
	for uid: int in command.unit_ids:
		var u: Unit = world.units.get(uid, null) as Unit
		if u == null or not u.is_colonist():
			continue
		# v16: переход в сектор, где у владельца уже 200 юнитов, запрещён (лимит на владельца).
		if u.sector_id != target_sector and not world.can_owner_enter_sector(u.owner, target_sector, data):
			if reason == "":
				reason = "sector_full"
			continue
		var tc: Array = command.params.get("target_cell", [-1, -1]) as Array
		var target_cell: Vector2i = Vector2i(-1, -1)
		if tc.size() >= 2:
			target_cell = Vector2i(int(tc[0]), int(tc[1]))
		if target_cell.x >= 0:
			var dest_sector: Sector = world.get_sector(target_sector)
			var dest_cell: SectorCell = dest_sector.cell_at_vec(target_cell) if dest_sector != null else null
			if dest_cell == null or not dest_cell.passable:
				return {"ok": false, "reason": "bad target cell"}
		var err: String = sim.movement.start_travel(world, u, target_sector, target_cell)
		if err == "":
			# v16: уход в поход — отступление из текущей дуэли.
			world.withdraw_units_from_duels([uid])
			started += 1
		elif reason == "":
			reason = err
	if started == 0:
		return {"ok": false, "reason": reason if reason != "" else "no traveler", "started": 0}
	return {"ok": true, "reason": "", "started": started, "sector_id": target_sector}


## Этап R: разбор своего готового здания. Внутри не должно быть колонистов.
## Возвращает половину стоимости (целые единицы) на склад колонии, освобождает гекс.
func _do_dismantle_building(command: Command) -> Dictionary:
	var b: Building = world.get_building(int(command.params.get("building_id", command.target_id)))
	if b == null:
		return {"ok": false, "reason": "no building"}
	var colony: Colony = world.get_colony(b.colony_id)
	if colony == null or colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	if not b.complete:
		return {"ok": false, "reason": "not built"}
	for key: Variant in world.work_tasks.keys():
		var tw: WorkTask = world.work_tasks[key] as WorkTask
		if tw != null and tw.kind == WorkTask.UPGRADE_BUILDING and tw.building == b:
			return {"ok": false, "reason": "upgrade in progress"}
	var sector: Sector = world.get_sector(b.sector_id)
	var cells_all: Array[Vector2i] = BuildingFootprint.building_cells(b)
	# Юнит в любой клетке footprint (в т.ч. дальней) блокирует снос.
	if sector != null:
		for pos: Vector2i in cells_all:
			var cc: SectorCell = sector.cell_at_vec(pos)
			if cc != null and not cc.unit_ids.is_empty():
				return {"ok": false, "reason": "workers inside"}
	var entry: Dictionary = data.building_entry(b.type_id)
	var cost: Dictionary = entry.get("cost", {}) as Dictionary
	var refunded: Dictionary = {}
	for key: Variant in cost.keys():
		var rid: String = String(key)
		var back: float = floor(float(cost[key]) * 0.5)
		if back > 0.0:
			colony.add_stock(rid, back)
			refunded[rid] = back
	colony.buildings.erase(b)
	world.buildings.erase(b.id)
	if sector != null:
		for pos2: Vector2i in cells_all:
			var c2: SectorCell = sector.cell_at_vec(pos2)
			if c2 != null and c2.occupant_id == b.id:
				c2.occupant_id = 0
				c2.occupant_kind = ""
				c2.entry_blocked = false
	return {"ok": true, "reason": "", "building_id": b.id, "type_id": b.type_id, "refunded": refunded, "cells": cells_all}


## Перенос готового своего здания на свободную клетку в радиусе колонии.
## Сохраняет тот же Building (тип, рецепт, recipe_progress, склад, слоты работников),
## переносит occupancy старой/новой клетки; колонистов внутри старой клетки быть не должно,
## на новой клетке не должно быть юнитов/зданий/ценных ресурсов. Стоимость — 0.
## Работники, чьи приказы указывали на старое место, теряют приказ и переназначаются
## ScheduleSystem/ProductionSystem по новому b.cell. При отказе мир не меняется.
func _do_move_building(command: Command) -> Dictionary:
	var b: Building = world.get_building(int(command.params.get("building_id", command.target_id)))
	if b == null:
		return {"ok": false, "reason": "no building"}
	var colony: Colony = world.get_colony(b.colony_id)
	if colony == null or colony.owner != command.player:
		return {"ok": false, "reason": "not_owner"}
	if not b.complete:
		return {"ok": false, "reason": "not built"}
	for key0: Variant in world.work_tasks.keys():
		var tw0: WorkTask = world.work_tasks[key0] as WorkTask
		if tw0 != null and tw0.kind == WorkTask.UPGRADE_BUILDING and tw0.building == b:
			return {"ok": false, "reason": "upgrade in progress"}
	var sector: Sector = world.get_sector(b.sector_id)
	if sector == null:
		return {"ok": false, "reason": "no sector"}
	var old_cell: Vector2i = b.cell
	var new_cell: Vector2i = command.target_cell
	# Проверка ВСЕХ новых клеток footprint (старые клетки b разрешены, но юнитов в них нет)
	# и всех старых клеток на юнитов; при отказе мир не меняется.
	var mv_reason: String = BuildingFootprint.move_reason(world, colony, b, new_cell)
	if mv_reason != "":
		return {"ok": false, "reason": mv_reason}
	var old_cells: Array[Vector2i] = BuildingFootprint.building_cells(b)
	var new_cells: Array[Vector2i] = BuildingFootprint.cells(new_cell, b.footprint, sector)
	# Снимаем старую occupancy со всех старых клеток и занимаем все новые.
	for old_pos: Vector2i in old_cells:
		var oc: SectorCell = sector.cell_at_vec(old_pos)
		if oc != null and oc.occupant_id == b.id:
			oc.occupant_id = 0
			oc.occupant_kind = ""
			oc.entry_blocked = false
	for new_pos: Vector2i in new_cells:
		var nc: SectorCell = sector.cell_at_vec(new_pos)
		if nc != null:
			nc.occupant_id = b.id
			nc.occupant_kind = "building"
			nc.entry_blocked = false
	b.cell = new_cell
	b.cells = new_cells
	# Работники, привязанные к старому месту, теряют приказ (очередь/патруль не трогаем
	# у тех, кто просто шёл мимо): система расписания сама отправит их к новому месту.
	for key: Variant in world.units.keys():
		var u: Unit = world.units[key] as Unit
		if u == null:
			continue
		if u.order_task_id == b.id or (u.auto_order and old_cells.has(u.order_cell)):
			u.clear_orders()
	# У готового здания задач стройки нет, но на всякий случай синхронизируем ссылки.
	for key2: Variant in world.work_tasks.keys():
		var tw: WorkTask = world.work_tasks[key2] as WorkTask
		if tw != null and tw.building == b:
			tw.cell = new_cell
	return {"ok": true, "reason": "", "building_id": b.id, "type_id": b.type_id,
		"from": [old_cell.x, old_cell.y], "to": [new_cell.x, new_cell.y],
		"cells": new_cells}


# ---------------------------------------------------------------- Этап 6: query_actions (меню ПКМ)

## Список действий для сектора: [{action, enabled, reason, cost?}].
## UI только показывает этот список и отправляет выбранное действие командой.
## Вид, камера и выделение сюда не входят; меню мир не меняет.
func query_actions(player_id: int, sector_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sector: Sector = world.get_sector(sector_id)
	if sector == null:
		return out
	var colony: Colony = world.colony_in_sector(sector_id)
	var known: bool = world.is_sector_known(player_id, sector_id)
	out.append({"action": Command.TRAVEL, "enabled": known, "reason": "" if known else "not explored", "sector_id": sector_id})
	if colony == null:
		var found_cfg: Dictionary = data.colony_cfg("found", {}) as Dictionary
		var fail: String = world.found_failure(player_id, sector_id,
			found_cfg.get("cost", {}) as Dictionary, int(found_cfg.get("min_sector_hops", 2)))
		out.append({"action": Command.FOUND_SETTLEMENT, "enabled": fail == "", "reason": fail,
			"cost": found_cfg.get("cost", {})})
		out.append({"action": Command.EXPLORE, "enabled": not known, "reason": "" if not known else "explored"})
		return out
	if colony.owner == player_id:
		out.append({"action": "enter_colony", "enabled": true, "reason": "", "colony_id": colony.id})
		out.append({"action": Command.RENAME_SETTLEMENT, "enabled": true, "reason": "", "colony_id": colony.id})
		var logistics: Dictionary = data.settlement_cfg("logistics")
		out.append({"action": Command.SEND_RESOURCES, "enabled": bool(logistics.get("implemented", false)),
			"reason": "" if bool(logistics.get("implemented", false)) else String(logistics.get("reason", "logistics_not_implemented"))})
		out.append({"action": Command.DESTROY_SETTLEMENT, "enabled": true, "reason": "", "colony_id": colony.id,
			"needs_confirm": bool(data.settlement_cfg("destroy").get("needs_confirm", true))})
		return out
	# Чужое поселение.
	out.append({"action": Command.EXPLORE, "enabled": not known, "reason": "" if not known else "explored"})
	var ready: bool = bool(data.settlement_cfg("attack").get("ready", true))
	out.append({"action": Command.INVADE_SETTLEMENT, "enabled": ready, "reason": "" if ready else "combat_not_ready",
		"colony_id": colony.id})
	var loot: Dictionary = data.settlement_cfg("loot")
	var loot_reason: String = ""
	if bool(loot.get("requires_unprotected", true)) and not defenders_in_sector(colony.sector_id, colony.owner).is_empty():
		loot_reason = "defenders_alive"
	elif world.loot_blocked(colony.id):
		loot_reason = "loot_cooldown"
	out.append({"action": Command.LOOT_SETTLEMENT, "enabled": loot_reason == "", "reason": loot_reason,
		"colony_id": colony.id})
	var alliance: Dictionary = data.settlement_cfg("alliance")
	out.append({"action": Command.SET_ALLIANCE, "enabled": bool(alliance.get("implemented", false)),
		"reason": "" if bool(alliance.get("implemented", false)) else String(alliance.get("reason", "alliances_not_implemented"))})
	return out


# ---------------------------------------------------------------- Вспомогательное

## Отправить юнита в клетку или на соседнюю с ней (по Чебышёву <= 1).
func _send_near(u: Unit, target: Vector2i) -> bool:
	if _chebyshev(u.cell, target) <= 1:
		return true
	var sector: Sector = world.get_sector(u.sector_id)
	if sector == null:
		return false
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var spot: Vector2i = Vector2i(target.x + dx, target.y + dy)
			var c: SectorCell = sector.cell_at_vec(spot)
			if c == null or not c.passable or not c.is_free():
				continue
			if sim.movement.issue_move(world, u, spot):
				return true
	return sim.movement.issue_move(world, u, target)


static func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Этап 3: перенести юнита в клетку другого (или того же) сектора с согласованной
## занятостью: старая клетка освобождается (если её занимал именно он), новая
## занимается (если свободна). Нужно для основателя поселения при FOUND_SETTLEMENT.
func _move_unit_to_cell(w: WorldState, u: Unit, to_sector: int, to_cell: Vector2i) -> void:
	if u == null:
		return
	var old_sector: Sector = w.get_sector(u.sector_id)
	var old_cell: SectorCell = old_sector.cell_at_vec(u.cell) if old_sector != null else null
	var new_sector: Sector = w.get_sector(to_sector)
	var nc: SectorCell = new_sector.cell_at_vec(to_cell) if new_sector != null else null
	# v16: occupancy хранится в unit_ids; уважаем лимит клетки и сектора.
	if nc == null or not nc.can_unit_enter(w.max_units_per_cell(data)):
		return
	if to_sector != u.sector_id and not w.can_owner_enter_sector(u.owner, to_sector, data):
		return
	if old_cell != null:
		old_cell.remove_unit(u.id)
	nc.add_unit(u.id, w.max_units_per_cell(data))
	if to_sector != u.sector_id:
		# Отряд существует только в одном секторе: переход разрывает его.
		w.leave_squad_on_sector_change(u)
	u.sector_id = to_sector
	u.cell = to_cell
	u.render_pos = Vector2(to_cell.x, to_cell.y)
	u.path.clear()
	u.move_progress = 0.0
	u.blocked_ticks = 0
