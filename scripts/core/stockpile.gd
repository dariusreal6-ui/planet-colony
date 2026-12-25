class_name Stockpile
extends RefCounted
## Склад поселения (этап 5): отдельная сущность с player_id.
## Хранит ресурсы по player_id и помечен "visibility": "private" —
## другие игроки не должны видеть содержимое (слой видимости появится позже).
## Допущение: у колонии один склад; Colony.stock — та же самая ссылка на Dictionary,
## поэтому старый код colony.stock_of/add_stock/pay продолжает работать.

const VISIBILITY: String = "private"

var id: int = 0
var player_id: int = 1
var colony_id: int = 0
## Содержимое: res_id -> количество (ссылка, общая с Colony.stock).
var stock: Dictionary = {}
var visibility: String = VISIBILITY


func stock_of(res_id: String) -> float:
	return float(stock.get(res_id, 0.0))


func add_stock(res_id: String, amount: float) -> float:
	var add: float = maxf(amount, 0.0)
	if add <= 0.0:
		return 0.0
	stock[res_id] = stock_of(res_id) + add
	return add


func can_afford(cost: Dictionary) -> bool:
	for key: Variant in cost.keys():
		if stock_of(String(key)) + 1e-6 < float(cost[key]):
			return false
	return true


## Списать стоимость. Если не хватает — false, склад не меняется.
func pay(cost: Dictionary) -> bool:
	if not can_afford(cost):
		return false
	for key: Variant in cost.keys():
		var res_id: String = String(key)
		stock[res_id] = maxf(stock_of(res_id) - float(cost[key]), 0.0)
	return true


func total() -> float:
	var sum: float = 0.0
	for key: Variant in stock.keys():
		sum += float(stock[key])
	return sum


## Общий склад всех ресурсов игрока: сумма складов его колоний.
func total_of(res_id: String) -> float:
	return stock_of(res_id)
