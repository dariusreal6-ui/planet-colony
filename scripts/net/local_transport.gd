class_name LocalTransport
extends NetworkTransport
## Локальный транспорт (раздел 2.4): один процесс, команды кладутся в общую
## CommandQueue. Это единственный работающий путь изменения мира.
## Для проверок детерминизма хранит отправленные/полученные хеши.

var queue: CommandQueue = null
var input_delay: int = 2
## Журнал отправленных команд (для тестов): [{tick, type, player, execute_tick}]
var sent: Array[Dictionary] = []
## Хеши состояний: tick -> hash (свои и «удалённые» для сверки).
var local_hashes: Dictionary = {}
var remote_hashes: Dictionary = {}


func _init(p_queue: CommandQueue = null, p_input_delay: int = 2) -> void:
	queue = p_queue if p_queue != null else CommandQueue.new()
	input_delay = p_input_delay


func send_command(cmd: Command) -> void:
	if cmd == null:
		return
	if cmd.execute_tick < 0:
		cmd.execute_tick = cmd.issued_tick + input_delay
	queue.add(cmd)
	sent.append({
		"tick": cmd.issued_tick,
		"execute_tick": cmd.execute_tick,
		"type": cmd.type,
		"player": cmd.player,
	})


func poll_commands(tick: int) -> Array:
	return queue.take_due(tick)


func send_state_hash(tick: int, hash_value: int) -> void:
	local_hashes[tick] = hash_value


func poll_remote_hashes(tick: int) -> Array:
	if not remote_hashes.has(tick):
		return []
	return remote_hashes[tick] as Array
