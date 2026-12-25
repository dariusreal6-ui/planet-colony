class_name CommandProcessor
extends RefCounted
## Единый слой обработки команд: валидирует команду и применяет её к состоянию мира.
## Отображение и UI не меняют мир напрямую — только через этот класс.
## На этапе 7 сервер будет вызывать тот же процессор для команд, пришедших по сети.

var world: WorldState = null
var data: GameData = null
var sim: Simulation = null

const QUEUE_LIMIT: int = 512

## Очередь команд, поданных между тиками (исполняются в начале следующего тика).
var _queue: Array[Command] = []

## Результаты последних команд: {"ok": bool, "reason": String, "results": [...]}
var last_result: Dictionary = {}


func _init(p_world: WorldState, p_data: GameData, p_sim: Simulation) -> void:
	world = p_world
	data = p_data
	sim = p_sim


## Поставить команду в очередь (так команды приходят от UI за кадр).
func enqueue(command: Command) -> void:
	if command == null or _queue.size() >= QUEUE_LIMIT:
		return
	_queue.append(command)


## Обработать все команды в очереди. Вызывается один раз перед тиком.
func process_queue() -> void:
	if _queue.is_empty():
		return
	var pending: Array[Command] = _queue
	_queue = []
	for c: Command in pending:
		execute(c)


## Немедленное исполнение команды (валидация + применение).
func execute(command: Command) -> Dictionary:
	last_result = _execute_internal(command)
	return last_result


func _execute_internal(command: Command) -> Dictionary:
	if command == null:
		return {"ok": false, "reason": "null command"}
	if not _owns_units(command.player, command.unit_ids):
		return {"ok": false, "reason": "not owner"}
	# Обычные сравнения вместо match: константы другого класса надёжнее работают как значения.
	var t: String = command.type
	if t == Command.MOVE:
		return _do_move(command)
	if t == Command.STOP:
		return _do_stop(command)
	if t == Command.ATTACK:
		return {"ok": false, "reason": "combat is stage 3"}
	if t == Command.PATROL:
		return {"ok": false, "reason": "patrol is stage 2"}
	if t == Command.BUILD:
		return {"ok": false, "reason": "construction is stage 2"}
	if t == Command.GATHER:
		return {"ok": false, "reason": "gathering is stage 2"}
	if t == Command.RESEARCH:
		return {"ok": false, "reason": "research is stage 5"}
	return {"ok": false, "reason": "unknown command: " + t}


func _owns_units(player: int, unit_ids: Array[int]) -> bool:
	if unit_ids.is_empty():
		return false
	for uid: int in unit_ids:
		if not world.units.has(uid):
			return false
		if (world.units[uid] as Unit).owner != player:
			return false
	return true


func _do_move(command: Command) -> Dictionary:
	var moved: int = 0
	var failed: int = 0
	for uid: int in command.unit_ids:
		var u: Unit = world.units[uid]
		if sim.movement.issue_move(world, u, command.target_cell):
			moved += 1
		else:
			failed += 1
	if moved == 0:
		return {"ok": false, "reason": "unreachable", "moved": 0, "failed": failed}
	return {"ok": true, "reason": "", "moved": moved, "failed": failed}


func _do_stop(command: Command) -> Dictionary:
	for uid: int in command.unit_ids:
		(world.units[uid] as Unit).clear_orders()
	return {"ok": true, "reason": "", "stopped": command.unit_ids.size()}
