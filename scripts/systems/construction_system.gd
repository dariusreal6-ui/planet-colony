class_name ConstructionSystem
extends SimSystem
## Заглушка строительства. Стройка зданий и время постройки — этап 2.


func system_name() -> String:
	return "construction"


func tick(_world: WorldState, _dt: float) -> void:
	pass
