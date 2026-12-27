class_name Colony
extends RefCounted
## Колония: стадия развития, население, плодородие земли, склад и постройки.
## Чистые данные без узлов сцены; меняется только через команды и системы тика.

var id: int = 0
var owner: int = 1
var sector_id: int = 0
var cell: Vector2i = Vector2i.ZERO
## Индекс стадии в data/colony.json -> stages (0 — аванпост).
var stage: int = 0
var population: int = 1
## Плодородие F (0..F_max): растёт само, падает от добычи (этап 2).
var fertility: float = 0.5
## Склад колонии: res_id -> количество (общий Dictionary со Stockpile.stock, этап 5).
var stock: Dictionary = {}
## Давление добычи за текущий цикл плодородия (H_t в формуле).
var harvest_pressure: float = 0.0
var buildings: Array[Building] = []
var founded_tick: int = 0
## Этап 5: id склада колонии (Stockpile в WorldState.stockpiles; stock — тот же Dictionary).
var stockpile_id: int = 0
## Этап 6 (глобальная карта): отображаемое имя поселения. В state_hash НЕ входит:
## переименование — визуальное действие (раздел «Вид, камера, ... не входят в state_hash»).
var name: String = ""


func stock_of(res_id: String) -> float:
	return float(stock.get(res_id, 0.0))


func add_stock(res_id: String, amount: float) -> float:
	var add: float = maxf(amount, 0.0)
	if add <= 0.0:
		return 0.0
	stock[res_id] = stock_of(res_id) + add
	return add


## Хватает ли склада на все позиции cost ({res_id: количество}).
func can_afford(cost: Dictionary) -> bool:
	for key: Variant in cost.keys():
		if stock_of(String(key)) + 1e-6 < float(cost[key]):
			return false
	return true


## Списать стоимость со склада. Если не хватает — возвращает false и ничего не меняет.
func pay(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for key: Variant in cost.keys():
		var res_id: String = String(key)
		stock[res_id] = maxf(stock_of(res_id) - float(cost[key]), 0.0)
	return true


## Вместимость по жилью: стадия + завершённые постройки.
func housing(data: GameData) -> int:
	var cap: int = 0
	var stages: Array = data.colony_stages()
	if stage >= 0 and stage < stages.size():
		cap += int((stages[stage] as Dictionary).get("housing", 0))
	for b: Building in buildings:
		if b.complete:
			cap += int(data.building_provides(b.type_id).get("housing", 0))
	return cap


## Прибавка к скорости восстановления плодородия g от завершённых построек.
func fertility_bonus(data: GameData) -> float:
	var bonus: float = 0.0
	for b: Building in buildings:
		if b.complete:
			bonus += float(data.building_provides(b.type_id).get("fertility_g", 0.0))
	return bonus


func stage_id(data: GameData) -> String:
	var stages: Array = data.colony_stages()
	if stage < 0 or stage >= stages.size():
		return ""
	return String((stages[stage] as Dictionary).get("id", ""))


func stage_entry(data: GameData) -> Dictionary:
	var stages: Array = data.colony_stages()
	if stage < 0 or stage >= stages.size():
		return {}
	return stages[stage] as Dictionary


## Сколько еды у колонии (этап 5).
func food_stock() -> float:
	return stock_of("food")


## Есть ли следующая стадия (и её описание): {} — колония уже максимальна.
func next_stage_entry(data: GameData) -> Dictionary:
	var stages: Array = data.colony_stages()
	if stage + 1 >= stages.size():
		return {}
	return stages[stage + 1] as Dictionary


# ---------------------------------------------------------------- Склад / ратуша / носильщики

## Первое готовое здание указанного типа в колонии (по порядку постройки) или null.
func building_of_type(type_id: String) -> Building:
	for b: Building in buildings:
		if b != null and b.complete and b.type_id == type_id:
			return b
	return null


## Готовый Склад колонии ("" — если ещё не построен). Стартовой ратуши больше нет.
func warehouse() -> Building:
	return building_of_type("warehouse")


## Готовая Ратуша колонии (появляется только после UPGRADE_BUILDING склада).
func town_hall() -> Building:
	return building_of_type("town_hall")


## Центр колонии для визуала/логистики: Ратуша, иначе Склад, иначе null.
func city_center() -> Building:
	var th: Building = town_hall()
	if th != null:
		return th
	return warehouse()


func has_town_hall() -> bool:
	return town_hall() != null


## Суммарное число слотов носильщиков: worker_slots готовых складов и ратуш.
func carrier_slots_total() -> int:
	var total: int = 0
	for b: Building in buildings:
		if b != null and b.complete and (b.type_id == "warehouse" or b.type_id == "town_hall"):
			total += maxi(0, b.worker_slots)
	return total
