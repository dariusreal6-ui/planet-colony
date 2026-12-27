class_name SquadSystem
extends SimSystem
## v17: автосбор отряда после 5 секунд (50 тиков) стоянки без дела в одной клетке.
##
## Система идёт ПОСЛЕДНЕЙ в тике (после движения, боя, стройки, расписания, колоний):
## так она видит итоговые приказы/флаги тика. Вся логика — WorldState.auto_squad_tick(),
## таймеры — Unit.idle_ticks / Unit.idle_cell (входят в to_dict/from_dict и state_hash).
##
## Условия автосбора (SquadSystem):
##  - 2..10 живых своих юнитов одного владельца в ОДНОЙ клетке (если в клетке уже есть
##    отряд — не дублируем/не смешиваем);
##  - каждый кандидат: не в отряде, не движется, не в бою, без патруля/очереди приказов,
##    приказ ORDER_NONE или ORDER_HOLD (не спит/не работает);
##  - каждый из стоящих в клетке кандидатов непрерывно простоял >= 50 тиков (5 с при 10 тик/с).
## Отряд создаётся как FORM_SQUAD: лидер — минимальный id, первые 10 по id; Squad.auto_formed=true;
## WorldState.last_auto_squad — событие последнего автосбора (наблюдаемость, не в hash/сейв).


func system_name() -> String:
	return "squad"


func tick(world: WorldState, _dt: float) -> void:
	if world == null:
		return
	world.auto_squad_tick()
