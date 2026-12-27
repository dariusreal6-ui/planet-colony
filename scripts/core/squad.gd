class_name Squad
extends RefCounted
## Отряд (v16): группа из 2..10 юнитов одного владельца в одном секторе.
## Участники ходят и сражаются вместе; HUD показывает общую полосу HP
## (WorldState.squad_hp суммирует здоровье живых участников).
## Состав эксклюзивен: юнит состоит максимум в одном отряде (Unit.squad_id).
## Отряд с менее чем 2 живыми участниками автоматически распускается.
##
## Поля order_kind/order_cell/target_unit_id — агрегированное состояние приказа
## (derived из приказов участников, см. WorldState.refresh_all_squad_orders).
## in_combat — выставляет CombatSystem на время дуэли (включая резерв).

var id: int = 0
var owner: int = 1
var sector_id: int = 0
## Живые участники (по возрастанию id; порядок задаёт FORM_SQUAD).
var member_ids: Array[int] = []
var leader_id: int = 0
## Клетка лидера (отряд собирается в одной клетке; при движении обновляется).
var cell: Vector2i = Vector2i.ZERO
## Произвольное имя (необязательное, для HUD).
var name: String = ""

## Агрегированный приказ: "" | Unit.ORDER_MOVE | ORDER_ATTACK_MOVE | ORDER_ATTACK | ORDER_HOLD.
var order_kind: String = ""
var order_cell: Vector2i = Vector2i(-1, -1)
## id цели для ORDER_ATTACK (0 — нет).
var target_unit_id: int = 0
## Отряд участвует в дуэли (любой из участников, включая резерв).
var in_combat: bool = false
## v17: true — отряд создан автоматическим сбором (5 с стоянки), false — ручной FORM_SQUAD.
var auto_formed: bool = false


func size() -> int:
	return member_ids.size()


func has_member(unit_id: int) -> bool:
	return member_ids.has(unit_id)


## Сериализация (сейв/сеть). from_dict(to_dict()) — полный round-trip.
func to_dict() -> Dictionary:
	return {
		"id": id,
		"owner": owner,
		"sector_id": sector_id,
		"member_ids": Array(member_ids),
		"leader_id": leader_id,
		"cell": [cell.x, cell.y],
		"name": name,
		"order_kind": order_kind,
		"order_cell": [order_cell.x, order_cell.y],
		"target_unit_id": target_unit_id,
		"in_combat": in_combat,
		"auto_formed": auto_formed,
	}


func from_dict(d: Dictionary) -> void:
	id = int(d.get("id", 0))
	owner = int(d.get("owner", 1))
	sector_id = int(d.get("sector_id", 0))
	member_ids.clear()
	for raw: Variant in (d.get("member_ids", []) as Array):
		member_ids.append(int(raw))
	leader_id = int(d.get("leader_id", 0))
	var c: Array = d.get("cell", [0, 0]) as Array
	if c.size() >= 2:
		cell = Vector2i(int(c[0]), int(c[1]))
	name = String(d.get("name", ""))
	order_kind = String(d.get("order_kind", ""))
	var oc: Array = d.get("order_cell", [-1, -1]) as Array
	if oc.size() >= 2:
		order_cell = Vector2i(int(oc[0]), int(oc[1]))
	target_unit_id = int(d.get("target_unit_id", 0))
	in_combat = bool(d.get("in_combat", false))
	auto_formed = bool(d.get("auto_formed", false))
