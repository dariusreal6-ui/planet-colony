class_name CombatSystem
extends SimSystem
## Заглушка боя. Полная логика (здоровье, урон, дальность, броня, укрытия) — этап 3.


func system_name() -> String:
	return "combat"


func tick(_world: WorldState, _dt: float) -> void:
	pass
