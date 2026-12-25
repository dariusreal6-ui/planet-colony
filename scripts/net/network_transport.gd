class_name NetworkTransport
extends RefCounted
## Интерфейс транспорта команд (раздел 2.4). В этой версии реализован только
## LocalTransport (один процесс). Когда появится ENet, меняется только транспорт,
## а механики и CommandProcessor остаются те же.

## Отправить команду (положить в очередь на её execute_tick).
func send_command(_cmd: Command) -> void:
	pass


## Забрать команды, готовые к исполнению на этом тике.
func poll_commands(_tick: int) -> Array:
	return []


## Отправить хеш состояния партнёрам (для сверки детерминизма).
func send_state_hash(_tick: int, _hash: int) -> void:
	pass


## Забрать хеши, которые прислали партнёры.
func poll_remote_hashes(_tick: int) -> Array:
	return []
