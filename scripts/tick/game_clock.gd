class_name GameClock
extends RefCounted
## Игровые часы: пауза и множитель скорости. Логика тикает фиксированно, часы лишь решают,
## сколько тиков выполнить за кадр.

var speed: float = 1.0
var paused: bool = false
var last_speed: float = 1.0

const SPEED_STEPS: Array = [0.5, 1.0, 2.0, 4.0]


func effective_speed() -> float:
	return 0.0 if paused else speed


func toggle_pause() -> void:
	paused = not paused


func set_speed(value: float) -> void:
	speed = clampf(value, 0.0, 8.0)
	if speed > 0.0:
		last_speed = speed


func cycle_speed() -> float:
	var idx: int = SPEED_STEPS.find(speed)
	idx = (idx + 1) % SPEED_STEPS.size()
	speed = float(SPEED_STEPS[idx])
	return speed
