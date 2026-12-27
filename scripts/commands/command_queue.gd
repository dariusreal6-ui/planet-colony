class_name CommandQueue
extends RefCounted
## Очередь команд, индексированная по тикам (раздел 2.2).
## Команда лежит в корзине execute_tick и забирается ровно на своём тике.
## Очередь — часть состояния мира (world.command_queue), поэтому она входит в state_hash.
##
## Внутри корзины — обычные Array (без типизированных массивов): так меньше
## шансов получить ошибку приведения во время рантайма.

## execute_tick -> Array (элементы — Command)
var buckets: Dictionary = {}
var count: int = 0


func add(cmd: Command) -> void:
	if cmd == null:
		return
	var t: int = cmd.execute_tick if cmd.execute_tick >= 0 else 0
	if not buckets.has(t):
		var fresh: Array = []
		buckets[t] = fresh
	(buckets[t] as Array).append(cmd)
	count += 1


## Забрать все команды с execute_tick <= tick (в том числе опоздавшие — их
## отклонит CommandProcessor с причиной "late_command").
## Порядок: по (execute_tick, player_id, seq) — детерминированный.
func take_due(tick: int) -> Array[Command]:
	var due: Array[Command] = []
	var keys: Array = buckets.keys()
	keys.sort()
	for key: Variant in keys:
		if int(key) > tick:
			continue
		var arr: Array = buckets[key] as Array
		for item: Variant in arr:
			var c: Command = item as Command
			if c != null:
				due.append(c)
		buckets.erase(key)
	due.sort_custom(_cmd_less)
	count = 0
	for key: Variant in buckets.keys():
		count += (buckets[key] as Array).size()
	return due


## Забрать только команды ровно этого тика (без опоздавших).
func take_exact(tick: int) -> Array[Command]:
	var out: Array[Command] = []
	if not buckets.has(tick):
		return out
	var arr: Array = buckets[tick] as Array
	buckets.erase(tick)
	var sorted: Array = arr.duplicate()
	sorted.sort_custom(_cmd_less)
	for item: Variant in sorted:
		var c: Command = item as Command
		if c != null:
			out.append(c)
	count -= out.size()
	if count < 0:
		count = 0
	return out


## Импорт команды, принятой хостом по сети (этап 7). execute_tick/issued_tick/seq
## уже назначены хостом-арбитром и НЕ пересчитываются — иначе разъедется state_hash.
## Возвращает false для null или команды без тика исполнения.
func import_remote(cmd: Command) -> bool:
	if cmd == null or cmd.execute_tick < 0:
		return false
	add(cmd)
	return true


func has_pending() -> bool:
	return count > 0


## Забрать из очереди все команды одного типа в детерминированном порядке
## (execute_tick, player, seq). Нужно для команд темпа на паузе: мир стоит,
## но снять паузу можно.
func take_type(type_id: String) -> Array[Command]:
	var taken: Array[Command] = []
	for c: Command in all_sorted():
		if c.type != type_id:
			continue
		var key: int = c.execute_tick if c.execute_tick >= 0 else 0
		if not buckets.has(key):
			continue
		var arr: Array = buckets[key] as Array
		var idx: int = arr.find(c)
		if idx < 0:
			continue
		arr.remove_at(idx)
		count -= 1
		if arr.is_empty():
			buckets.erase(key)
		taken.append(c)
	if count < 0:
		count = 0
	return taken


func pending_at(tick: int) -> int:
	if not buckets.has(tick):
		return 0
	return (buckets[tick] as Array).size()


func clear() -> void:
	buckets.clear()
	count = 0


## Все команды в очереди в детерминированном порядке (для state_hash).
func all_sorted() -> Array[Command]:
	var out: Array[Command] = []
	var all: Array = []
	for key: Variant in buckets.keys():
		for item: Variant in (buckets[key] as Array):
			all.append(item)
	all.sort_custom(_cmd_less)
	for item: Variant in all:
		var c: Command = item as Command
		if c != null:
			out.append(c)
	return out


## Детерминированный порядок: execute_tick, затем player_id, затем seq (раздел 2.6).
static func _cmd_less(a: Variant, b: Variant) -> bool:
	var ca: Command = a as Command
	var cb: Command = b as Command
	if ca == null or cb == null:
		return false
	if ca.execute_tick != cb.execute_tick:
		return ca.execute_tick < cb.execute_tick
	if ca.player != cb.player:
		return ca.player < cb.player
	return ca.seq < cb.seq
