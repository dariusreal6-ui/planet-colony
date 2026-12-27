class_name WorkTask
extends RefCounted
## Задача на работу колонистов: стройка здания, повышение стадии колонии или основание новой.
## Стоимость оплачивается в момент выдачи команды; в тике только копится работа.

const CONSTRUCT: String = "construct"
const UPGRADE: String = "upgrade"
const FOUND: String = "found"
## Улучшение готового здания (warehouse -> town_hall): после работы b.type_id = upgrade_to.
const UPGRADE_BUILDING: String = "upgrade_building"

var id: int = 0
var kind: String = CONSTRUCT
var owner: int = 0
## Колония-заказчик (для CONSTRUCT/UPGRADE — она же и получатель).
var colony_id: int = 0
## Сектор, в котором ведётся работа (важно для FOUND — колония-заказчик в другом секторе).
var sector_id: int = 0
## Здание для kind == CONSTRUCT (для остальных — null).
var building: Building = null
## Клетка, вокруг которой должны стоять работники (стройплощадка / центр колонии / место колонии).
var cell: Vector2i = Vector2i.ZERO
var work_required: float = 0.0
var work_done: float = 0.0
## Целевой type_id для kind == UPGRADE_BUILDING ("" — не используется).
var upgrade_to: String = ""


func is_complete() -> bool:
	return work_done >= work_required
