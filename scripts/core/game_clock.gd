class_name GameClock
extends RefCounted
## Игровые часы: пауза и множитель скорости. Логика тикает фиксированно, часы лишь решают,
## сколько тиков выполнить за кадр.
##
## Этап 3: часы лежат в WorldState (world.time_clock()), поэтому темп ОБЩИЙ на всех игроков:
## команда TIME_CONTROL от любого игрока меняет тот же объект, который читает симуляция.
## Скорости как в HOI: x1 / x2 / x4, плюс пауза.

## Допустимые скорости (кнопки x1 / x2 / x4 в панели времени).
const SPEED_STEPS: Array = [1.0, 2.0, 4.0]

var speed: float = 1.0
var paused: bool = false
var last_speed: float = 1.0


func effective_speed() -> float:
	return 0.0 if paused else speed


func toggle_pause() -> bool:
	paused = not paused
	return paused


func set_paused(value: bool) -> void:
	paused = value


## Установить скорость. Значение притягивается к ближайшей ступени x1 / x2 / x4.
func set_speed(value: float) -> void:
	speed = _snap(value)
	last_speed = speed


## Ближайшая допустимая ступень скорости.
## При равном расстоянии (например 3.0 между x2 и x4) берём БОЛЬШУЮ ступень:
## так кнопка панели не «срезает» вниз неожиданно для игрока.
func _snap(value: float) -> float:
	var best: float = float(SPEED_STEPS[0])
	var best_dist: float = absf(value - best)
	for step: Variant in SPEED_STEPS:
		var s: float = float(step)
		var dist: float = absf(value - s)
		if dist <= best_dist:
			best = s
			best_dist = dist
	return best


## Стрелка «быстрее» (+1) / «медленнее» (−1): шаг по ступеням.
## Как в HOI, шаг скорости снимает паузу — игра продолжает идти на новой скорости.
func step_speed(direction: int) -> float:
	if direction == 0:
		return speed
	var idx: int = step_index()
	idx = clampi(idx + (1 if direction > 0 else -1), 0, SPEED_STEPS.size() - 1)
	speed = float(SPEED_STEPS[idx])
	last_speed = speed
	if paused:
		paused = false
	return speed


func speed_up() -> float:
	return step_speed(1)


func speed_down() -> float:
	return step_speed(-1)


## Индекс текущей скорости в SPEED_STEPS (0 — x1, 1 — x2, 2 — x4).
func step_index() -> int:
	var idx: int = SPEED_STEPS.find(speed)
	if idx < 0:
		idx = SPEED_STEPS.find(_snap(speed))
	return maxi(idx, 0)


## Переключить скорость по кругу (совместимость с прежним поведением).
func cycle_speed() -> float:
	var idx: int = (step_index() + 1) % SPEED_STEPS.size()
	speed = float(SPEED_STEPS[idx])
	last_speed = speed
	return speed
