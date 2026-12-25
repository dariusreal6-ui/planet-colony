class_name SimSystem
extends RefCounted
## Базовый класс системы симуляции. Системы вызываются в фиксированном порядке из Simulation.


func system_name() -> String:
	return "system"


## Один логический тик. dt — длительность тика в секундах (1 / tick_rate).
func tick(_world: WorldState, _dt: float) -> void:
	pass
