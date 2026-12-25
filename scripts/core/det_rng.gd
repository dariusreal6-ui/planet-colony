class_name DetRng
extends RefCounted
## Детерминированный генератор случайных чисел (xorshift32).
## В ядре запрещены глобальные randf()/randi(): случайность берётся только отсюда,
## поэтому одинаковый seed всегда даёт одинаковый результат.

var _state: int = 1


func _init(seed_value: int = 1) -> void:
	_state = (seed_value ^ 0x9E3779B9) & 0xFFFFFFFF
	if _state == 0:
		_state = 0x6D2B79F5


## Следующее 32-битное беззнаковое целое (0 .. 2^32-1).
func next_u32() -> int:
	var x: int = _state
	# Все значения маскируются до 32 бит, поэтому сдвиг вправо >> корректен
	# (число всегда неотрицательно в 64-битном int).
	x = (x ^ ((x << 13) & 0xFFFFFFFF)) & 0xFFFFFFFF
	x = (x ^ (x >> 17)) & 0xFFFFFFFF
	x = (x ^ ((x << 5) & 0xFFFFFFFF)) & 0xFFFFFFFF
	_state = x
	return x


## Случайное дробное число в [0, 1).
func randf() -> float:
	return float(next_u32()) / 4294967296.0


## Целое в диапазоне [from, to] включительно.
func randi_range(from: int, to: int) -> int:
	if to <= from:
		return from
	return from + (next_u32() % (to - from + 1))


func chance(probability: float) -> bool:
	if probability <= 0.0:
		return false
	if probability >= 1.0:
		return true
	return self.randf() < probability


## Взвешенный выбор индекса из массива весов (веса > 0).
## Важно: только self.randf(), иначе внутри класса вызовется глобальный randf() движка.
func pick_weighted(weights: Array) -> int:
	var total: float = 0.0
	for w: Variant in weights:
		total += maxf(0.0, float(w))
	if total <= 0.0:
		return 0
	var roll: float = self.randf() * total
	var acc: float = 0.0
	for i: int in range(weights.size()):
		acc += maxf(0.0, float(weights[i]))
		if roll < acc:
			return i
	return weights.size() - 1


## Независимый, но воспроизводимый поток от текущего состояния (для секторов, систем и т.п.).
func fork(salt: int = 0) -> DetRng:
	var s: int = (next_u32() ^ ((salt * 2654435761) & 0xFFFFFFFF)) & 0xFFFFFFFF
	var child: DetRng = DetRng.new(s & 0xFFFFFFFF)
	return child


## Сохранение/восстановление состояния (для реплеев и сети на следующих этапах).
func get_state() -> int:
	return _state


func set_state(state: int) -> void:
	_state = state & 0xFFFFFFFF
	if _state == 0:
		_state = 0x6D2B79F5
