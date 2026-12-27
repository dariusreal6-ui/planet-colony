class_name TestNetworkLocal
extends RefCounted

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
## Этап 7: юнит/интеграционные тесты сетевого слоя БЕЗ реального сокета.
##  - сериализация Command.to_dict/from_dict для всех типов (params, Vector2i, вложенные массивы);
##  - CommandQueue.import_remote: seq/execute_tick не пересчитываются, порядок take_due;
##  - LobbyState.to_dict/from_dict (JSON-совместимый снапшот лобби, local-флаги);
##  - неактивный Net (автозагрузка) не вмешивается в сингл/тесты;
##  - мини-lockstep: два одинаковых GameSession, команды импортируются на границе тика
##    (как в NetManager.before_local_tick) -> state_hash совпадает на КАЖДОМ тике 1..40,
##    команды (SET_PRIORITY/TIME_CONTROL/MOVE) применяются на execute_tick у обоих.
## РЕАЛЬНЫЙ ENet (два процесса) проверяется отдельно: tools/mp_two_process.gd.

const SEED: int = 20261225
const DELAY: int = 4
const END_TICK: int = 40


static func run_all() -> bool:
	var ok: bool = true
	ok = _test_command_roundtrip() and ok
	ok = _test_import_remote() and ok
	ok = _test_lobby_snapshot() and ok
	ok = _test_net_inactive_api() and ok
	ok = _test_lockstep_barrier_simulation() and ok
	return ok


# ---------------------------------------------------------------- helpers

static func _work_order() -> Array[String]:
	return ["mining", "construction", "cooking", "plants", "animals", "crafting",
		"research", "medicine", "haul", "clean", "foraging", "hunting"]


static func _pick_unit(session: GameSession) -> Unit:
	var ids: Array = session.world.units.keys()
	ids.sort()
	for key: Variant in ids:
		var u: Unit = session.world.units[key] as Unit
		if u != null and u.owner == 1:
			return u
	return null


static func _pick_work_type(data: GameData, u: Unit, skip: Array) -> String:
	for wt: String in _work_order():
		if skip.has(wt) or not data.has_work_type(wt):
			continue
		var entry: Dictionary = data.work_type_entry(wt)
		if data.requires_failure(entry, u.skill_level(data.requires_skill(entry))) == "":
			return wt
	return ""


static func _pick_move_cell(session: GameSession, u: Unit) -> Vector2i:
	var sec: Sector = session.world.get_sector(u.sector_id)
	if sec == null:
		return u.cell
	for radius: int in range(1, 5):
		for dy: int in range(-radius, radius + 1):
			for dx: int in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dy)) != radius:
					continue
				var c: Vector2i = u.cell + Vector2i(dx, dy)
				var cell: SectorCell = sec.cell_at_vec(c)
				if cell != null and cell.passable and cell.is_free():
					return c
	return u.cell


## Хостская половина протокола: назначить seq/тики и положить в очередь.
static func _host_accept(session: GameSession, cmd: Command, accept_tick: int) -> Dictionary:
	var w: WorldState = session.world
	cmd.player = 1
	cmd.issued_tick = accept_tick
	cmd.seq = w.next_command_seq
	w.next_command_seq += 1
	cmd.execute_tick = accept_tick + DELAY
	w.command_queue.add(cmd)
	return {"command": cmd.to_dict(), "accept_tick": accept_tick}


## Клиентская половина: импорт на границе accept_tick -> accept_tick+1.
static func _client_import_due(session: GameSession, staged: Array[Dictionary]) -> Array[Dictionary]:
	var keep: Array[Dictionary] = []
	for e: Dictionary in staged:
		if int(e.get("accept_tick", 0)) <= session.world.tick:
			var c: Command = Command.from_dict(e.get("command", {}) as Dictionary)
			session.world.command_queue.import_remote(c)
			session.world.next_command_seq = maxi(session.world.next_command_seq, c.seq + 1)
		else:
			keep.append(e)
	return keep


# ---------------------------------------------------------------- 1. Сериализация команд

static func _test_command_roundtrip() -> bool:
	var t: MiniTest = MiniTest.new("Сеть: Command.to_dict/from_dict для всех типов (params, Vector2i)")
	var cmds: Array[Command] = [
		Command.make_move(1, [1, 2], Vector2i(3, 4)),
		Command.make_move(2, [7], Vector2i(-1, 5), true),
		Command.make_attack_move(1, [1], Vector2i(5, 5), true),
		Command.make_hold_position(1, [1], true),
		Command.make_stop(1, [1]),
		Command.make_attack(1, [1], 7),
		Command.make_patrol(1, [1], [Vector2i(1, 1), Vector2i(2, 2), Vector2i(3, 1)], true),
		Command.make_gather(1, [1], Vector2i(2, 2)),
		Command.make_hunt(1, [1], Vector2i(4, 3)),
		Command.make_build(1, 3, "house", Vector2i(4, 4), [1]),
		Command.make_assign_build(1, [1], 11),
		Command.make_upgrade_building(1, 11, [1]),
		Command.make_set_weekly_block(1, 1, 3, 12, "work"),
		Command.make_travel(1, [1], 2, Vector2i(5, 6)),
		Command.make_travel(1, [1], 2),
		Command.make_dismantle_building(1, 11),
		Command.make_move_building(1, 11, Vector2i(6, 6)),
		Command.make_found_colony(1, [1], Vector2i(5, 5)),
		Command.make_upgrade_colony(1, 3, [1]),
		Command.make_time_pause(1),
		Command.make_time_resume(2),
		Command.make_time_toggle_pause(1),
		Command.make_time_set_speed(2, 4.0),
		Command.make_time_speed_up(1),
		Command.make_time_speed_down(3),
		Command.make_teach(1, 1, 2, "mining"),
		Command.make_equip_item(1, 1, "iron_sword"),
		Command.make_unequip_item(1, 1, "weapon"),
		Command.make_start_research(1, "metallurgy"),
		Command.make_cancel_research(1, "metallurgy"),
		Command.make_remove_research(1, "forestry"),
		Command.make_move_research(1, "forestry", -1),
		Command.make_move_research_up(1, "forestry"),
		Command.make_move_research_down(1, "forestry"),
		Command.make_set_recipe(1, 5, "planks", [1]),
		Command.make_odd_job(1, [1], "odd_clean"),
		Command.make_found_settlement(1, 2, [1]),
		Command.make_destroy_settlement(1, 3),
		Command.make_rename_settlement(1, 3, "Новая заря"),
		Command.make_loot_settlement(1, 3),
		Command.make_invade_settlement(1, 3, [1, 2]),
		Command.make_send_resources(1, 1, 2, {"wood": 5.0, "food": 2.5}),
		Command.make_set_alliance(1, 2),
		Command.make_explore(1, 2),
		Command.make_set_priority(1, 4, "mining", 3),
		Command.make_set_schedule(1, 4, "weekday", 9, "work"),
		# v16: отряды и парный бой — команды тоже сериализуются для сети/реплеев.
		Command.make_form_squad(1, [1, 2, 3], "Щит"),
		Command.make_disband_squad(1, 3),
		Command.make_squad_move(1, 3, Vector2i(4, 5), true),
		Command.make_squad_attack_move(1, 3, Vector2i(4, 5)),
		Command.make_squad_attack(1, 3, 7),
		Command.make_squad_attack(1, 3, 0, Vector2i(2, 2)),
		Command.make_squad_stop(1, 3),
		Command.make_squad_hold(1, 3),
	]
	t.check(cmds.size() >= 53, "покрыты все семейства команд, включая отряды (%d шт.)" % cmds.size())
	var roundtrip_ok: bool = true
	var seen_types: Dictionary = {}
	for i: int in range(cmds.size()):
		var c: Command = cmds[i]
		c.issued_tick = 10 + i
		c.execute_tick = 14 + i
		c.seq = 100 + i
		var back: Command = Command.from_dict(c.to_dict())
		if back.to_dict() != c.to_dict():
			roundtrip_ok = false
			print("    round-trip не совпал: " + c.type)
		seen_types[c.type] = true
	t.check(roundtrip_ok, "to_dict -> from_dict без потерь для каждого типа")
	t.check(seen_types.has(Command.MOVE) and seen_types.has(Command.SET_PRIORITY)
		and seen_types.has(Command.TIME_CONTROL) and seen_types.has(Command.SET_RECIPE),
		"в наборе есть MOVE/SET_PRIORITY/TIME_CONTROL/SET_RECIPE")
	t.check(seen_types.has(Command.FORM_SQUAD) and seen_types.has(Command.DISBAND_SQUAD)
		and seen_types.has(Command.SQUAD_MOVE) and seen_types.has(Command.SQUAD_ATTACK_MOVE)
		and seen_types.has(Command.SQUAD_ATTACK) and seen_types.has(Command.SQUAD_STOP)
		and seen_types.has(Command.SQUAD_HOLD),
		"в наборе есть все 7 SQUAD-команд (FORM/DISBAND/MOVE/ATTACK_MOVE/ATTACK/STOP/HOLD)")

	# Vector2i целиком, включая (-1,-1); вложенные params (массив точек, словарь ресурсов).
	var patrol: Command = Command.make_patrol(1, [1], [Vector2i(1, 2), Vector2i(3, 4)], true)
	patrol.params["nested"] = {"a": [1, 2, {"b": true}], "f": 2.5}
	var patrol_back: Command = Command.from_dict(patrol.to_dict())
	t.equal(patrol_back.target_cell, Vector2i(-1, -1), "target_cell по умолчанию (-1,-1) сохранён")
	t.equal(patrol_back.params, patrol.params, "вложенные params (dict/array/float) сохранены")
	t.equal(patrol_back.unit_ids, [1] as Array[int], "unit_ids (Array[int]) сохранены")
	t.check(patrol_back.params.get("points", []) is Array and (patrol_back.params["points"] as Array).size() == 2,
		"patrol.points — массив из 2 точек")
	var mv: Command = Command.make_move(2, [9], Vector2i(7, 8), true)
	var mv_back: Command = Command.from_dict(mv.to_dict())
	t.equal(mv_back.target_cell, Vector2i(7, 8), "target_cell Vector2i(7,8) сохранён")
	t.equal(mv_back.player, 2, "player_id сохранён")
	t.equal(mv_back.params, {"append": true}, "params.append сохранён")
	t.equal(mv_back.type, Command.MOVE, "type сохранён")

	# from_dict делает глубокую копию params (сеть не должна делить мутабельные словари).
	var original: Command = Command.make_send_resources(1, 1, 2, {"wood": 5.0})
	var copied: Command = Command.from_dict(original.to_dict())
	(copied.params["resources"] as Dictionary)["wood"] = 99.0
	t.equal(float((original.params["resources"] as Dictionary)["wood"]), 5.0,
		"from_dict копирует вложенные params (оригинал не мутирован)")
	t.equal(copied.to_dict().get("cell", []), [-1, -1], "cell в словаре — [x,y]")
	t.equal(int((copied.to_dict().get("units", []) as Array).size()), 0, "units в словаре — массив")
	return t.finish()


# ---------------------------------------------------------------- 2. CommandQueue.import_remote

static func _test_import_remote() -> bool:
	var t: MiniTest = MiniTest.new("Сеть: CommandQueue.import_remote (seq/тики не пересчитываются, порядок take_due)")
	var q: CommandQueue = CommandQueue.new()
	var bad: Command = Command.make_stop(1, [1])
	bad.execute_tick = -1
	t.check(not q.import_remote(bad), "import_remote отклоняет команду с execute_tick < 0")
	t.check(not q.import_remote(null), "import_remote(null) -> false")
	t.equal(q.count, 0, "отклонённые команды не попали в очередь")

	# Разный порядок добавления: seq 2 (p2, exec 14), seq 1 (p1, exec 14), seq 3 (p1, exec 12).
	var c1: Command = Command.make_move(2, [5], Vector2i(1, 1))
	c1.issued_tick = 10
	c1.execute_tick = 14
	c1.seq = 2
	var c2: Command = Command.make_move(1, [4], Vector2i(2, 2))
	c2.issued_tick = 10
	c2.execute_tick = 14
	c2.seq = 1
	var c3: Command = Command.make_time_set_speed(1, 2.0)
	c3.issued_tick = 8
	c3.execute_tick = 12
	c3.seq = 3
	t.check(q.import_remote(c1), "import_remote(c1) -> true")
	t.check(q.import_remote(c2), "import_remote(c2) -> true")
	t.check(q.import_remote(c3), "import_remote(c3) -> true")
	t.equal(q.count, 3, "count=3 после импорта")
	t.equal(q.pending_at(14), 2, "pending_at(14)=2")
	t.equal(q.pending_at(12), 1, "pending_at(12)=1")
	var early: Array[Command] = q.take_due(11)
	t.equal(early.size(), 0, "take_due(11) пуст — команды ещё не наступили")
	t.equal(q.count, 3, "count не изменился после take_due(11)")
	var due: Array[Command] = q.take_due(14)
	t.equal(due.size(), 3, "take_due(14) вернул все 3 команды")
	var order_ok: bool = due.size() == 3 and due[0].seq == 3 and due[1].seq == 1 and due[2].seq == 2
	t.check(order_ok, "порядок take_due: (execute_tick, player, seq) = 3,1,2")
	if due.size() == 3:
		t.equal(due[0].execute_tick, 12, "c3.execute_tick сохранён (12)")
		t.equal(due[0].issued_tick, 8, "c3.issued_tick сохранён (8)")
		t.equal(due[0].type, Command.TIME_CONTROL, "c3.type сохранён")
		t.equal(due[0].player, 1, "c3.player сохранён")
		t.equal(due[1].player, 1, "c2.player сохранён")
		t.equal(due[2].player, 2, "c1.player сохранён")
		t.equal(due[2].target_cell, Vector2i(1, 1), "c1.target_cell сохранён")
	t.equal(q.count, 0, "count=0 после take_due")
	t.check(not q.has_pending(), "has_pending()=false")

	# Опоздавшая команда: take_due отдаёт её (решение late_command — в Simulation/CommandProcessor).
	var late: Command = Command.make_stop(1, [1])
	late.issued_tick = 1
	late.execute_tick = 5
	late.seq = 9
	q.import_remote(late)
	var got: Array[Command] = q.take_due(8)
	t.equal(got.size(), 1, "take_due(8) отдаёт опоздавшую (execute_tick 5 < 8)")
	if got.size() == 1:
		t.check(got[0].execute_tick < 8, "execute_tick опоздавшей < текущего тика (будет late_command)")
		t.equal(got[0].seq, 9, "seq опоздавшей сохранён")
	return t.finish()


# ---------------------------------------------------------------- 3. LobbyState snapshot

static func _test_lobby_snapshot() -> bool:
	var t: MiniTest = MiniTest.new("Сеть: LobbyState.to_dict/from_dict (снапшот лобби, JSON-совместимость)")
	var l: LobbyState = LobbyState.new()
	var h: LobbyPlayer = l.add_player("Хост", "human", true, true)
	h.ready = true
	var c: LobbyPlayer = l.add_player("Клиент", "orc", false, false)
	c.ready = true
	t.equal(h.id, 1, "хост получает id=1")
	t.equal(c.id, 2, "клиент получает id=2")
	var snap: Dictionary = l.to_dict()
	t.equal(int(snap.get("max_players", 0)), LobbyState.MAX_PLAYERS, "snapshot.max_players=4")
	t.equal(int(snap.get("next_id", 0)), 3, "snapshot.next_id=3")
	var raw_players: Array = snap.get("players", []) as Array
	t.equal(raw_players.size(), 2, "snapshot.players: 2 записи")
	if raw_players.size() == 2:
		var p0: Dictionary = raw_players[0] as Dictionary
		var p1: Dictionary = raw_players[1] as Dictionary
		t.equal(String(p0.get("nickname", "")), "Хост", "snapshot[0].nickname")
		t.check(bool(p0.get("is_host", false)), "snapshot[0].is_host=true")
		t.check(bool(p0.get("ready", false)), "snapshot[0].ready=true")
		t.equal(String(p1.get("faction", "")), "orc", "snapshot[1].faction=orc")
		t.check(not bool(p1.get("is_host", true)), "snapshot[1].is_host=false")

	# Через JSON (как если бы пакет шёл текстом): int поля восстанавливаются из float.
	var json_snap: Variant = JSON.parse_string(JSON.stringify(snap))
	t.check(json_snap is Dictionary, "снапшот сериализуется в JSON и обратно")
	var back: LobbyState = LobbyState.from_dict(json_snap as Dictionary)
	t.equal(back.count(), 2, "from_dict: 2 игрока")
	t.equal(back.next_id, 3, "from_dict: next_id=3")
	var bh: LobbyPlayer = back.host()
	t.check(bh != null and bh.id == 1 and bh.nickname == "Хост" and bh.is_host and bh.ready,
		"from_dict: хост восстановлен (id/nickname/is_host/ready)")
	var bme: LobbyPlayer = back.get_player(2)
	t.check(bme != null and bme.nickname == "Клиент" and bme.faction == "orc" and bme.ready and not bme.is_host,
		"from_dict: клиент восстановлен (nickname/faction/ready)")
	t.check(back.can_start(), "from_dict: can_start()=true (оба готовы)")

	# local-флаг приходит из снапшота хоста (у клиента Net переставляет его по local_player_id).
	t.check((back.players[0] as LobbyPlayer).local and not (back.players[1] as LobbyPlayer).local,
		"from_dict сохраняет local-флаги снапшота (клиент переопределяет их в Net)")

	# Клиент без сервера/пустой снапшот не падает.
	var empty: LobbyState = LobbyState.from_dict({})
	t.equal(empty.count(), 0, "from_dict({}): пустое лобби без ошибок")
	t.check(not empty.can_start(), "пустое лобби нельзя стартовать")
	var partial: LobbyState = LobbyState.from_dict({"players": [{"id": 7, "nickname": "X"}]})
	t.equal(partial.count(), 1, "from_dict: неполная запись игрока допустима")
	t.equal(partial.next_id, 8, "from_dict: next_id = max(id)+1 при отсутствии поля")
	t.equal(partial.get_player(7).faction, "human", "from_dict: faction по умолчанию human")
	t.check(not partial.get_player(7).ready, "from_dict: ready по умолчанию false")

	# Лимит 4 игроков и удаление.
	for i: int in range(2):
		var p: LobbyPlayer = l.add_player("Игрок %d" % (i + 3), "human", false, false)
		t.check(p != null, "добавлен игрок %d (в пределах MAX_PLAYERS)" % (i + 3))
	var fifth: LobbyPlayer = l.add_player("Лишний", "human", false, false)
	t.check(fifth == null, "пятый игрок не добавляется (MAX_PLAYERS=4)")
	t.equal(l.count(), 4, "в лобби 4 игрока")
	t.check(l.remove_player(2), "remove_player(2) -> true")
	t.equal(l.count(), 3, "после удаления 3 игрока")
	t.equal(l.get_player(2), null, "удалённый игрок не найден")
	t.check(not l.remove_player(999), "remove_player(несуществующего) -> false")
	return t.finish()


# ---------------------------------------------------------------- 4. Неактивный Net (автозагрузка)

static func _test_net_inactive_api() -> bool:
	var t: MiniTest = MiniTest.new("Сеть: неактивный Net (автозагрузка) не вмешивается в сингл/тесты")
	var data: GameData = GameData.get_instance()
	# ВАЖНО: в `--script`-прогоне autoload-имя `Net` не резолвится компилятором
	# (хотя узел /root/Net существует), поэтому берём его через NetRefHelper.get_net().
	var net: Node = NetRefHelper.get_net()
	t.check(net != null, "автозагрузка Net доступна через /root/Net")
	if net == null:
		return t.finish()
	t.equal(String(net.get("mode")), "off", "Net.mode=off без сети")
	t.check(not bool(net.call("is_host")) and not bool(net.call("is_client")), "is_host()/is_client() = false")
	t.check(not bool(net.call("is_network_game")), "is_network_game() = false")
	t.check(bool(net.call("can_advance", 0)), "can_advance() = true (тик не блокируется)")
	t.check(not bool(net.call("intercept_enqueue", Command.make_move(1, [1], Vector2i(1, 1)), null)),
		"intercept_enqueue() = false вне сети (команда идёт старым LocalTransport)")
	t.check(not bool(net.call("start_game", 123, {})), "start_game() вне режима хоста -> false")
	t.check((net.get("last_sync") as Dictionary).is_empty(), "last_sync пуст")
	t.check((net.get("command_trace") as Array).is_empty(), "command_trace пуст")
	t.equal(int(net.call("commands_applied_total")), 0, "commands_applied_total()=0")
	t.equal(int(net.call("host_tick")), -1, "host_tick()=-1")
	t.equal(int(net.get("PROTOCOL_VERSION")), 1, "PROTOCOL_VERSION=1")
	var delay_ticks: int = int(net.get("COMMAND_DELAY_TICKS"))
	t.check(delay_ticks >= 4, "COMMAND_DELAY_TICKS >= 4 (получено %d)" % delay_ticks)
	t.check(delay_ticks >= data.input_delay(), "запас команд >= input_delay")
	t.check(bool(net.call("is_command_allowed", Command.MOVE)), "whitelist: move разрешён")
	t.check(bool(net.call("is_command_allowed", Command.SET_PRIORITY)), "whitelist: set_priority разрешён")
	t.check(bool(net.call("is_command_allowed", Command.TIME_CONTROL)), "whitelist: time_control разрешён")
	t.check(not bool(net.call("is_command_allowed", "hack_the_world")), "whitelist: неизвестный тип запрещён")
	t.check(not bool(net.call("is_command_allowed", "")), "whitelist: пустой тип запрещён")

	# Контракт стартового пакета: WorldGenSettings.defaults().to_dict() -> from_dict -> to_dict.
	var gen_dict: Dictionary = WorldGenSettings.defaults().to_dict()
	var gen2: WorldGenSettings = WorldGenSettings.from_dict(gen_dict)
	t.equal(gen2.to_dict(), gen_dict, "WorldGenSettings: to_dict -> from_dict -> to_dict без потерь")
	t.equal(int(gen_dict.get("world_seed", -1)), int(data.default_seed()),
		"seed по умолчанию из настроек генерации совпадает с data.default_seed()")
	# leave_network() безопасен в выключенном состоянии (и вне дерева, как в --script тестах).
	net.call("leave_network")
	t.equal(String(net.get("mode")), "off", "leave_network() оставляет mode=off")
	return t.finish()


# ---------------------------------------------------------------- 5. Мини-lockstep (два процесса без сокета)

static func _test_lockstep_barrier_simulation() -> bool:
	var t: MiniTest = MiniTest.new("Сеть: мини-lockstep на границе тика -> state_hash совпадает на каждом тике 1..%d" % END_TICK)
	var data: GameData = GameData.get_instance()
	var gen_a: WorldGenSettings = WorldGenSettings.from_dict(WorldGenSettings.defaults().to_dict())
	var gen_b: WorldGenSettings = WorldGenSettings.from_dict(WorldGenSettings.defaults().to_dict())
	var host: GameSession = GameSession.new(SEED, data, [], gen_a, null)
	var client: GameSession = GameSession.new(SEED, data, [], gen_b, null)
	t.equal(host.world.planet.sectors.size(), client.world.planet.sectors.size(), "одинаковое число секторов у обоих")
	t.equal(host.state_hash(), client.state_hash(), "state_hash на тике 0 совпадает")
	t.equal(host.world.next_command_seq, 1, "next_command_seq стартует с 1")

	var uh: Unit = _pick_unit(host)
	var uc: Unit = _pick_unit(client)
	t.check(uh != null and uc != null and uh.id == uc.id, "выбран один и тот же колонист (id=%d)" % (uh.id if uh != null else -1))
	if uh == null or uc == null:
		return t.finish()

	var wt_host: String = _pick_work_type(data, uh, [])
	var wt_client: String = _pick_work_type(data, uc, [wt_host])
	if wt_client == "":
		wt_client = wt_host
	t.check(wt_host != "", "найден доступный вид работы для SET_PRIORITY (%s)" % wt_host)
	var val_host: int = 3 if int(uh.priorities.get(wt_host, 0)) != 3 else 4
	var val_client: int = 2 if int(uc.priorities.get(wt_client, 0)) != 2 else 1
	var dest: Vector2i = _pick_move_cell(host, uh)
	t.check(dest != uh.cell, "найдена свободная соседняя клетка для MOVE (%s)" % str(dest))

	# Команды: 2 от хоста (SET_PRIORITY + TIME_CONTROL speed 2.0), 2 от клиента (SET_PRIORITY + MOVE).
	var c_host_prio: Command = Command.make_set_priority(1, uh.id, wt_host, val_host)
	var c_host_time: Command = Command.make_time_set_speed(1, 2.0)
	var c_cli_prio: Command = Command.make_set_priority(1, uc.id, wt_client, val_client)
	var c_cli_move: Command = Command.make_move(1, [uc.id], dest)

	var staged: Array[Dictionary] = []
	var mismatch_ticks: Array[int] = []
	var applied_host_tick: int = -1
	var applied_client_tick: int = -1
	var speed_before: float = host.world.clock.speed
	for t_i: int in range(1, END_TICK + 1):
		# Клиент: импорт принятых команд на границе accept_tick -> accept_tick+1 (как NetManager).
		staged = _client_import_due(client, staged)
		host.sim.step(1.0 / float(data.tick_rate()))
		client.sim.step(1.0 / float(data.tick_rate()))
		# Сверяем состояние НА тике (до приёма новых команд): именно этот хеш уходит в сеть.
		# Хост принимает команды уже ПОСЛЕ шага тика, поэтому в h(t) они не входят ни у кого.
		if host.state_hash() != client.state_hash():
			mismatch_ticks.append(t_i)
		# Хост принимает команды после шага тика (как _rpc_command_request/_accept_host_command).
		if t_i == 12:
			staged.append(_host_accept(host, c_host_prio, 12))
			staged.append(_host_accept(host, c_host_time, 12))
		if t_i == 18:
			staged.append(_host_accept(host, c_cli_prio, 18))
			staged.append(_host_accept(host, c_cli_move, 18))
		if t_i == 15:
			t.equal(host.world.tick, 15, "тик 15: до execute_tick=16 команды ещё не применены")
			t.check(host.world.clock.speed == speed_before, "тик 15: скорость ещё прежняя")
		if t_i == 16 and applied_host_tick < 0:
			applied_host_tick = host.world.tick
			t.check(host.world.clock.speed == 2.0 and client.world.clock.speed == 2.0,
				"тик 16: TIME_CONTROL(speed 2.0) применён у обоих на execute_tick")
			t.equal(int((host.world.units[uh.id] as Unit).priorities.get(wt_host, 0)), val_host,
				"тик 16: SET_PRIORITY хоста применён")
			t.equal(int((client.world.units[uc.id] as Unit).priorities.get(wt_host, 0)), val_host,
				"тик 16: SET_PRIORITY хоста применён и у клиента")
		if t_i == 22 and applied_client_tick < 0:
			applied_client_tick = client.world.tick
			t.equal(int((host.world.units[uh.id] as Unit).priorities.get(wt_client, 0)), val_client,
				"тик 22: SET_PRIORITY клиента применён у хоста")
			t.equal(int((client.world.units[uc.id] as Unit).priorities.get(wt_client, 0)), val_client,
				"тик 22: SET_PRIORITY клиента применён у клиента")
			var oh: Unit = host.world.units[uh.id] as Unit
			var oc: Unit = client.world.units[uc.id] as Unit
			t.equal(oh.cell, oc.cell, "тик 22: позиция колониста одинакова (MOVE клиента)")
			t.equal(oh.order_kind, oc.order_kind, "тик 22: order_kind одинаков (MOVE клиента)")
			t.equal(host.world.next_command_seq, client.world.next_command_seq,
				"тик 22: next_command_seq одинаков (5) — входит в state_hash")
			t.equal(host.world.command_queue.count, client.world.command_queue.count,
				"тик 22: очередь команд пуста у обоих")
	# Хеш на каждом тике — включая тики, когда команды лежат в очереди (state_hash включает очередь).
	t.check(mismatch_ticks.is_empty(), "state_hash совпадает на каждом тике 1..%d (расхождения: %s)" % [END_TICK, str(mismatch_ticks)])
	t.check(applied_host_tick == 16 and applied_client_tick == 22, "команды применены на execute_tick (16 и 22)")
	t.equal(host.world.state_hashes, client.world.state_hashes, "world.state_hashes (тики 10..40) идентичны")
	t.equal(host.world.state_hashes.size(), 4, "снято 4 контрольных хеша (10,20,30,40)")
	t.equal(host.world.next_command_seq, 5, "next_command_seq=5 после 4 принятых команд")
	t.equal(host.commands.results.size(), client.commands.results.size(), "число результатов команд одинаково")
	return t.finish()
