extends Node
## Сетевой менеджер кооператива (этап 7): настоящий ENet-хост-сервер + клиенты.
## Автозагрузка `Net` (project.godot -> [autoload]).
##
## Архитектура (shared-colony co-op, 2–4 игрока):
##  - Хост = сервер (ENetMultiplayerPeer.create_server) и арбитр команд.
##  - Клиент подключается по адресу (create_client), получает лобби и стартовый пакет.
##  - Оба создают ОДИН И ТОТ ЖЕ мир: seed + WorldGenSettings из стартового пакета,
##    пустые слоты (как одиночная игра), общий player_id = 1. Оба управляют одной колонией.
##  - Все команды (и хоста, и клиента) проходят через хоста: он назначает seq,
##    issued_tick, execute_tick = accept_tick + COMMAND_DELAY_TICKS и рассылает команду.
##  - Клиент НЕ исполняет свою команду локально: он шлёт запрос хосту, а принятую
##    команду импортирует в CommandQueue ровно на том же тике-границе, что и хост.
##    Для этого хост после каждого тика шлёт `tick_done` (барьер): клиент шагает тик T
##    только после tick_done(T). Надёжный упорядоченный канал гарантирует, что команда,
##    принятая хостом на тике T, придёт клиенту ДО tick_done(T+1) и будет импортирована
##    на границе T -> T+1. Поэтому очереди команд и world.next_command_seq совпадают
##    на каждом тике, а state_hash (включает очередь команд) сходится.
##  - Хост на каждом hash-тике (tick % hash_interval == 0) рассылает {tick, state_hash};
##    клиент сравнивает со своим world.state_hash() и шлёт отчёт хосту.
##    Результат — в `last_sync` и `sync_history`, строки `NET_SYNC ...` в лог.
##
## ОГРАНИЧЕНИЯ (честно): shared-colony (у обоих player_id=1, отдельного владения нет);
## нет реконнекта, миграции хоста и догоняющей синхронизации состояния (при рассинхроне
## только WARN + отчёт, без resync); нет late-join в идущую партию; чат/пинг не входят;
## сохранение сетевой партии не синхронизируется; доверие к клиентским командам
## ограничено whitelist типов и принудительным player=1 (хост не проверяет содержимое
## params глубже, чем обычный CommandProcessor).

signal connected(peer_id: int)
signal disconnected(reason: String)
signal lobby_updated(lobby_dict: Dictionary)
signal game_started(start_packet: Dictionary)
signal sync_report(report: Dictionary)
signal error(message: String)
signal status_changed(status_text: String, detail: String)
signal command_accepted(seq: int)
signal command_applied(seq: int)

const DEFAULT_PORT: int = 7777
const MAX_PLAYERS: int = 4
const PROTOCOL_VERSION: int = 1
const BUILD_VERSION: String = "1.0.0"
## Запас тиков на доставку команды до её исполнения (config input_delay = 2).
## Барьерный импорт гарантирует доставку уже к следующему тику; запас нужен,
## чтобы команда гарантированно пришла до execute_tick даже при задержках канала.
const COMMAND_DELAY_TICKS: int = 4
## Сколько ждать подтверждения готовности клиента после старта партии (мс).
const CLIENT_READY_TIMEOUT_MS: int = 6000

const MODE_OFF: String = "off"
const MODE_HOST: String = "host"
const MODE_CLIENT: String = "client"

const CMD_TYPES: Array[String] = [
	"move", "stop", "attack", "patrol", "attack_move", "hold_position", "build",
	"gather", "hunt", "research", "found_colony", "upgrade_colony",
	"upgrade_building", "time_control", "teach", "equip_item", "unequip_item",
	"start_research", "cancel_research", "remove_research", "move_research",
	"set_recipe", "odd_job", "found_settlement", "destroy_settlement",
	"rename_settlement", "loot_settlement", "invade_settlement", "send_resources",
	"set_alliance", "explore", "set_priority", "set_schedule", "assign_build",
	"set_weekly_block", "travel", "dismantle_building", "move_building",
]

## "off" | "host" | "client"
var mode: String = MODE_OFF
## "off" | "connecting" | "handshake" | "lobby" | "playing" | "error" | "disconnected" | "ended"
var status: String = "off"
var error_text: String = ""
var port: int = DEFAULT_PORT
var address: String = "127.0.0.1"
## Авторитетная копия лобби у хоста / зеркало у клиента.
var lobby: LobbyState = null
## id локального игрока в лобби (хост = 1; клиенты 2..4). В партии все — player_id = 1.
var local_player_id: int = 0
var local_nickname: String = "Игрок"
var local_faction: String = "human"
var game_active: bool = false
var game_start_packet: Dictionary = {}

## Сводка последней сверки: {tick, host_hash, client_hash, ok, mismatches,
## last_ok_tick, commands_processed, ...}. Заполняется и у хоста, и у клиента.
var last_sync: Dictionary = {}
## История сверок: [{tick, host_hash, client_hash, ok, commands_processed}].
var sync_history: Array[Dictionary] = []
## Журнал применённых сетевых команд (одинаковый у хоста и клиента, если синхронно).
var command_trace: Array[Dictionary] = []
## Журнал принятых хостом команд (порядок seq; тоже одинаковый у обоих).
var accepted_trace: Array[Dictionary] = []

var _session: GameSession = null
var _peer: ENetMultiplayerPeer = null
var _closing: bool = false
var _peer_to_player: Dictionary = {}   # peer_id -> lobby player id (только хост)
var _player_to_peer: Dictionary = {}   # lobby player id -> peer_id
var _next_lobby_id: int = 1

# --- синхронизация тиков ---
var _host_tick: int = -1                # клиент: последний тик, разрешённый хостом
var _staged: Array[Dictionary] = []     # клиент: принятые, но ещё не импортированные команды
var _host_hashes: Dictionary = {}       # tick -> hash хоста (у клиента — полученные)
var _local_hashes: Dictionary = {}      # tick -> собственный hash
var _pending_client_hashes: Dictionary = {}
var _mismatches: int = 0
var _last_ok_tick: int = -1
var _applied_count: int = 0
var _accepted_count: int = 0            # хост: сколько команд принято и разослано
var _accepted_received: int = 0         # клиент: сколько принятых команд получено
var _late_count: int = 0
var _hash_interval: int = 10
var client_ready: bool = false
var _host_ready_deadline_ms: int = 0

# --- служебное для тестов/логов ---
var _last_hash_report_ms: int = 0
## Искусственная задержка доставки RPC в одну сторону, мс (0 — выключено).
## Нужна для проверки устойчивости барьерной синхронизации к пингу (--mp-latency=300).
## Все исходящие RPC идут через FIFO-outbox: порядок сообщений сохраняется,
## как в надёжном упорядоченном ENet-канале; задерживаются все сообщения одинаково.
var simulated_latency_ms: int = 0
var _outbox: Array[Dictionary] = []


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _process(_delta: float) -> void:
	if _outbox.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	while not _outbox.is_empty():
		var item: Dictionary = _outbox[0]
		if int(item.get("due_ms", 0)) > now:
			break
		_outbox.pop_front()
		_rpc_emit(item.get("method", &"") as StringName, item.get("args", []) as Array, int(item.get("target_id", 0)))


## Задать искусственную задержку в одну сторону (мс). RTT ≈ 2 × значение.
func set_simulated_latency(ms: int) -> void:
	simulated_latency_ms = clampi(ms, 0, 2000)
	print("NET_LATENCY one_way_ms=%d rtt_ms=%d" % [simulated_latency_ms, simulated_latency_ms * 2])


## Единая точка отправки RPC: при simulated_latency_ms > 0 кладёт в FIFO-outbox,
## иначе отправляет сразу. Порядок исходящих сообщений сохраняется (важно для барьера:
## команда, принятая на тике T, уходит раньше tick_done(T+1)).
func _rpc_out(method: StringName, args: Array, target_id: int = 0) -> void:
	if simulated_latency_ms <= 0:
		_rpc_emit(method, args, target_id)
		return
	_outbox.append({
		"due_ms": Time.get_ticks_msec() + simulated_latency_ms,
		"method": method,
		"args": args,
		"target_id": target_id,
	})


## Динамический вызов @rpc-метода (явный match: без variadic-магии, типы проверяются).
func _rpc_emit(method: StringName, args: Array, target_id: int) -> void:
	if multiplayer == null or multiplayer.multiplayer_peer == null:
		return
	if target_id == 0:
		if mode == MODE_HOST:
			if not _has_clients():
				return
		elif mode == MODE_CLIENT:
			if not _client_link_ok():
				return
		else:
			return
	elif mode == MODE_HOST:
		if multiplayer.get_peers().find(target_id) < 0:
			return
	match method:
		&"_rpc_hello":
			if target_id > 0:
				_rpc_hello.rpc_id(target_id, args[0] as Dictionary)
		&"_rpc_ready_request":
			if target_id > 0:
				_rpc_ready_request.rpc_id(target_id, bool(args[0]))
		&"_rpc_faction_request":
			if target_id > 0:
				_rpc_faction_request.rpc_id(target_id, String(args[0]))
		&"_rpc_welcome":
			if target_id > 0:
				_rpc_welcome.rpc_id(target_id, int(args[0]))
		&"_rpc_reject":
			if target_id > 0:
				_rpc_reject.rpc_id(target_id, String(args[0]))
		&"_rpc_lobby_snapshot":
			if target_id > 0:
				_rpc_lobby_snapshot.rpc_id(target_id, args[0] as Dictionary)
			else:
				_rpc_lobby_snapshot.rpc(args[0] as Dictionary)
		&"_rpc_start_game":
			if target_id > 0:
				_rpc_start_game.rpc_id(target_id, args[0] as Dictionary)
			else:
				_rpc_start_game.rpc(args[0] as Dictionary)
		&"_rpc_client_ready":
			if target_id > 0:
				_rpc_client_ready.rpc_id(target_id)
		&"_rpc_command_request":
			if target_id > 0:
				_rpc_command_request.rpc_id(target_id, args[0] as Dictionary)
		&"_rpc_command_accepted":
			if target_id > 0:
				_rpc_command_accepted.rpc_id(target_id, args[0] as Dictionary, int(args[1]))
			else:
				_rpc_command_accepted.rpc(args[0] as Dictionary, int(args[1]))
		&"_rpc_tick_done":
			if target_id > 0:
				_rpc_tick_done.rpc_id(target_id, int(args[0]))
			else:
				_rpc_tick_done.rpc(int(args[0]))
		&"_rpc_state_hash":
			if target_id > 0:
				_rpc_state_hash.rpc_id(target_id, int(args[0]), int(args[1]))
			else:
				_rpc_state_hash.rpc(int(args[0]), int(args[1]))
		&"_rpc_hash_report":
			if target_id > 0:
				_rpc_hash_report.rpc_id(target_id, int(args[0]), int(args[1]), int(args[2]), int(args[3]))


# ================================================================ Публичный API

func is_host() -> bool:
	return mode == MODE_HOST


func is_client() -> bool:
	return mode == MODE_CLIENT


func is_networked() -> bool:
	return mode != MODE_OFF


## Идёт ли сетевая партия (команды перехватываются, тики идут по барьеру).
func is_network_game() -> bool:
	return game_active and mode != MODE_OFF


## Создать лобби и поднять ENet-сервер. Возвращает true при успехе.
func host_game(p_port: int = DEFAULT_PORT, nickname: String = "Хост", faction: String = "human") -> bool:
	_teardown_peer()
	reset_state()
	_closing = false
	mode = MODE_HOST
	port = p_port
	address = "127.0.0.1"
	local_nickname = _clean_nickname(nickname)
	local_faction = faction if faction != "" else "human"
	var new_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: int = new_peer.create_server(port, MAX_PLAYERS - 1)
	if err != OK:
		mode = MODE_OFF
		_fail("Не удалось открыть ENet-сервер на порту %d (код %d)" % [port, err])
		return false
	_peer = new_peer
	multiplayer.multiplayer_peer = new_peer
	_next_lobby_id = 1
	_next_lobby_init()
	_set_status("lobby", "Лобби создано: порт %d" % port)
	print("NET_HOST port=%d nickname=%s protocol=%d" % [port, local_nickname, PROTOCOL_VERSION])
	return true


## Подключиться к хосту по ENet. Возвращает true, если попытка запущена
## (успех/ошибка соединения придут сигналами connected/error).
func join_game(p_address: String = "127.0.0.1", p_port: int = DEFAULT_PORT, nickname: String = "Клиент", faction: String = "human") -> bool:
	_teardown_peer()
	reset_state()
	_closing = false
	mode = MODE_CLIENT
	address = p_address.strip_edges() if p_address.strip_edges() != "" else "127.0.0.1"
	port = p_port
	local_nickname = _clean_nickname(nickname)
	local_faction = faction if faction != "" else "human"
	var new_peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	var err: int = new_peer.create_client(address, port)
	if err != OK:
		mode = MODE_OFF
		_fail("Не удалось начать подключение к %s:%d (код %d)" % [address, port, err])
		return false
	_peer = new_peer
	multiplayer.multiplayer_peer = new_peer
	_set_status("connecting", "Подключение к %s:%d…" % [address, port])
	print("NET_JOIN address=%s port=%d nickname=%s" % [address, port, local_nickname])
	return true


## Закрыть соединение и вернуть менеджер в исходное состояние (без сигнала disconnected).
func leave_network() -> void:
	_closing = true
	_teardown_peer()
	_closing = false
	reset_state()
	_set_status("off", "Сеть отключена")
	print("NET_LEAVE")


## Сбросить всё сетевое состояние (не трогая открытый peer). Используется при старте/выходе.
func reset_state() -> void:
	lobby = null
	local_player_id = 0
	game_active = false
	game_start_packet = {}
	_session = null
	_peer_to_player.clear()
	_player_to_peer.clear()
	_next_lobby_id = 1
	_host_tick = -1
	_staged.clear()
	_host_hashes.clear()
	_local_hashes.clear()
	_pending_client_hashes.clear()
	_mismatches = 0
	_last_ok_tick = -1
	_applied_count = 0
	_accepted_count = 0
	_accepted_received = 0
	_late_count = 0
	client_ready = false
	_host_ready_deadline_ms = 0
	last_sync = {}
	sync_history.clear()
	command_trace.clear()
	accepted_trace.clear()
	error_text = ""
	_hash_interval = 10
	_last_hash_report_ms = 0
	_outbox.clear()
	# simulated_latency_ms намеренно НЕ сбрасывается: его ставят из CLI/теста до/после старта.
	# mode/port/address/status намеренно не сбрасываются: их ставят host_game/join_game/leave_network.


## Привязать созданную GameSession (после game_started). Для хоста запускает ожидание
## готовности клиента, для клиента — шлёт хосту client_ready.
func bind_session(p_session: GameSession) -> void:
	_session = p_session
	if p_session != null and p_session.data != null:
		_hash_interval = maxi(1, p_session.data.hash_interval())
	var now: int = Time.get_ticks_msec()
	if mode == MODE_HOST and game_active:
		_host_ready_deadline_ms = now + CLIENT_READY_TIMEOUT_MS
		if _has_clients() and not client_ready:
			print("NET_HOST_WAIT_CLIENT_READY timeout_ms=%d" % CLIENT_READY_TIMEOUT_MS)
	elif mode == MODE_CLIENT and game_active:
		_rpc_out(&"_rpc_client_ready", [], 1)
		print("NET_CLIENT_READY_SENT tick0")


## Хост: запустить партию. seed/gen_settings — одинаковые для всех.
func start_game(seed_value: int = -1, gen_settings_dict: Dictionary = {}) -> bool:
	if mode != MODE_HOST or game_active or lobby == null:
		return false
	if lobby.count() < 2 or not lobby.can_start():
		return false
	var gs: WorldGenSettings = WorldGenSettings.from_dict(gen_settings_dict) if not gen_settings_dict.is_empty() else WorldGenSettings.defaults()
	var s: int = seed_value if seed_value >= 0 else gs.world_seed
	gs.world_seed = s
	gs.clamp_values()
	var packet: Dictionary = {
		"protocol": PROTOCOL_VERSION,
		"version": BUILD_VERSION,
		"seed": s,
		"gen_settings": gs.to_dict(),
		"lobby": lobby.to_dict(),
		"host_id": local_player_id,
		"start_tick": 0,
	}
	reset_sync_state()
	game_start_packet = packet.duplicate(true)
	game_active = true
	_host_tick = 0
	_set_status("playing", "Партия запущена: seed %d" % s)
	if _has_clients():
		_rpc_out(&"_rpc_start_game", [packet])
	print("NET_START role=host seed=%d players=%d delay_ticks=%d" % [s, lobby.count(), COMMAND_DELAY_TICKS])
	emit_signal("game_started", packet.duplicate(true))
	return true


## Хост: сменить готовность (свою) или разослать снапшот. Клиент: запрос хосту.
func send_ready(ready: bool) -> void:
	if mode == MODE_HOST:
		if lobby == null or game_active:
			return
		lobby.set_ready(local_player_id, ready)
		_broadcast_lobby()
	elif mode == MODE_CLIENT:
		_rpc_out(&"_rpc_ready_request", [ready], 1)


## Хост: сменить свою фракцию. Клиент: запрос хосту.
func send_faction(faction: String) -> void:
	if faction == "":
		return
	if mode == MODE_HOST:
		if lobby == null or game_active:
			return
		lobby.set_faction(local_player_id, faction)
		_broadcast_lobby()
	elif mode == MODE_CLIENT:
		_rpc_out(&"_rpc_faction_request", [faction], 1)


# ---------------------------------------------------------------- Синхронизация: геттеры

func host_tick() -> int:
	return _host_tick


func commands_accepted_total() -> int:
	return _accepted_count if mode == MODE_HOST else _accepted_received


func commands_applied_total() -> int:
	return _applied_count


func late_commands_total() -> int:
	return _late_count


func mismatch_count() -> int:
	return _mismatches


func peer_count() -> int:
	if mode == MODE_HOST:
		return 1 + multiplayer.get_peers().size()
	if mode == MODE_CLIENT:
		return maxi(2, lobby.count()) if lobby != null else 2
	return 0


func state_hashes_local() -> Dictionary:
	return _local_hashes.duplicate()


# ================================================================ Хуки симуляции / команд

## Вызывается CommandProcessor.enqueue(). true — команда обработана сетевым путём.
## Клиент: НЕ исполняет локально, только шлёт запрос хосту. Хост: принимает, назначает
## seq/тики, кладёт в свою очередь и рассылает всем клиентам.
func intercept_enqueue(command: Command, world: WorldState) -> bool:
	if command == null or world == null or not game_active or mode == MODE_OFF:
		return false
	if mode == MODE_CLIENT:
		if not _client_link_ok():
			print("NET_WARN клиент не подключён к хосту — команда %s отброшена" % command.type)
			return true
		_rpc_out(&"_rpc_command_request", [command.to_dict()], 1)
		print("NET_CMD_SENT role=client type=%s" % command.type)
		return true
	if mode == MODE_HOST:
		if _session == null or _session.world != world:
			return false
		_accept_host_command(command, "host")
		return true
	return false


## Вызывается Simulation.step() ПЕРЕД инкрементом world.tick: можно ли шагнуть тик.
## Хост ждёт client_ready (с таймаутом); клиент шагает T только после tick_done(T).
func can_advance(world_tick: int) -> bool:
	if not game_active or mode == MODE_OFF:
		return true
	if mode == MODE_HOST:
		if not client_ready and _has_clients():
			if Time.get_ticks_msec() < _host_ready_deadline_ms:
				return false
			client_ready = true
			print("NET_WARN client_ready timeout — старт без подтверждения клиента")
		return true
	if mode == MODE_CLIENT:
		return _host_tick >= world_tick + 1
	return true


## Вызывается Simulation.step() перед инкрементом тика: клиент импортирует принятые
## хостом команды, у которых accept_tick <= текущего тика (граница accept_tick -> +1).
func before_local_tick(world: WorldState) -> void:
	if mode != MODE_CLIENT or not game_active or _staged.is_empty():
		return
	var keep: Array[Dictionary] = []
	for entry: Dictionary in _staged:
		if int(entry.get("accept_tick", 0)) <= world.tick:
			var c: Command = Command.from_dict(entry.get("command", {}) as Dictionary)
			if world.command_queue.import_remote(c):
				world.next_command_seq = maxi(world.next_command_seq, c.seq + 1)
				print("NET_CMD_IMPORT seq=%d type=%s accept_tick=%d exec_tick=%d at_tick=%d" % [
					c.seq, c.type, int(entry.get("accept_tick", 0)), c.execute_tick, world.tick])
			else:
				print("NET_WARN import_remote rejected seq=%d type=%s" % [c.seq, c.type])
		else:
			keep.append(entry)
	_staged = keep


## Вызывается Simulation.step() ПОСЛЕ шага и хеширования: хост рассылает tick_done.
func after_local_tick(tick: int) -> void:
	if mode != MODE_HOST or not game_active:
		return
	if _has_clients():
		_rpc_out(&"_rpc_tick_done", [tick])


## Вызывается Simulation._maybe_hash() после world.state_hash().
func notify_local_hash(tick: int, hash_value: int) -> void:
	if not game_active or mode == MODE_OFF:
		return
	_local_hashes[tick] = hash_value
	if mode == MODE_HOST:
		_host_hashes[tick] = hash_value
		if _has_clients():
			_rpc_out(&"_rpc_state_hash", [tick, hash_value])
		print("NET_HASH role=host tick=%d hash=%d" % [tick, hash_value])
	elif mode == MODE_CLIENT:
		if _host_hashes.has(tick):
			_client_compare_hash(tick, hash_value)
		else:
			_pending_client_hashes[tick] = hash_value


## Вызывается Simulation._process_commands() после успешного/отклонённого execute.
func notify_command_executed(command: Command, result: Dictionary, tick: int) -> void:
	if not game_active or command == null or command.seq <= 0 or mode == MODE_OFF:
		return
	_applied_count += 1
	var rec: Dictionary = {
		"seq": command.seq,
		"type": command.type,
		"player": command.player,
		"execute_tick": command.execute_tick,
		"tick": tick,
		"ok": bool(result.get("ok", false)),
		"reason": String(result.get("reason", "")),
	}
	# Короткий срез результата (только простые типы) — для доказательства применения.
	var res: Dictionary = {}
	for k: Variant in ["moved", "queued", "failed", "speed", "paused", "unit_id", "work_type", "value", "building_id", "workers"]:
		if result.has(k):
			res[k] = result[k]
	if not res.is_empty():
		rec["result"] = res
	command_trace.append(rec)
	print("NET_CMD_APPLIED role=%s seq=%d type=%s tick=%d exec_tick=%d ok=%s reason=%s" % [
		mode, command.seq, command.type, tick, command.execute_tick,
		str(bool(result.get("ok", false))), String(result.get("reason", ""))])
	command_applied.emit(command.seq)


## Вызывается Simulation._process_commands(), если команда опоздала (late_command).
func notify_late_command(command: Command, tick: int) -> void:
	_late_count += 1
	print("NET_WARN late_command role=%s seq=%d type=%s exec_tick=%d tick=%d" % [
		mode, command.seq if command != null else -1, command.type if command != null else "?",
		command.execute_tick if command != null else -1, tick])


func reset_sync_state() -> void:
	_staged.clear()
	_host_hashes.clear()
	_local_hashes.clear()
	_pending_client_hashes.clear()
	_mismatches = 0
	_last_ok_tick = -1
	_applied_count = 0
	_accepted_count = 0
	_accepted_received = 0
	_late_count = 0
	client_ready = false
	_host_ready_deadline_ms = 0
	last_sync = {}
	sync_history.clear()
	command_trace.clear()
	accepted_trace.clear()
	_host_tick = -1


static func is_command_allowed(type_id: String) -> bool:
	return CMD_TYPES.has(type_id)


# ================================================================ Приём/отправка команд (хост)

func _accept_host_command(command: Command, origin: String) -> void:
	if _session == null or _session.world == null or not game_active:
		return
	var w: WorldState = _session.world
	var accept_tick: int = w.tick
	command.player = 1  # shared-colony: оба игрока управляют колонией player_id=1
	command.issued_tick = accept_tick
	command.seq = w.next_command_seq
	w.next_command_seq += 1
	command.execute_tick = accept_tick + COMMAND_DELAY_TICKS
	w.command_queue.add(command)
	_accepted_count += 1
	accepted_trace.append({
		"seq": command.seq,
		"type": command.type,
		"player": command.player,
		"accept_tick": accept_tick,
		"execute_tick": command.execute_tick,
	})
	print("NET_CMD_ACCEPTED role=host seq=%d type=%s origin=%s accept_tick=%d exec_tick=%d" % [
		command.seq, command.type, origin, accept_tick, command.execute_tick])
	if _has_clients():
		_rpc_out(&"_rpc_command_accepted", [command.to_dict(), accept_tick])
	command_accepted.emit(command.seq)


func _client_compare_hash(tick: int, client_hash: int) -> void:
	var host_hash: int = int(_host_hashes.get(tick, 0))
	var ok: bool = host_hash == client_hash
	if ok:
		_last_ok_tick = maxi(_last_ok_tick, tick)
	else:
		_mismatches += 1
		print("NET_SYNC_MISMATCH role=client tick=%d host_hash=%d client_hash=%d" % [tick, host_hash, client_hash])
	last_sync = {
		"tick": tick,
		"host_hash": host_hash,
		"client_hash": client_hash,
		"ok": ok,
		"mismatches": _mismatches,
		"last_ok_tick": _last_ok_tick,
		"commands_processed": _applied_count,
		"accepted_commands": _accepted_received,
		"late_commands": _late_count,
	}
	_record_sync(last_sync)
	print("NET_SYNC role=client tick=%d host_hash=%d client_hash=%d ok=%s mismatches=%d last_ok_tick=%d commands_processed=%d" % [
		tick, host_hash, client_hash, str(ok), _mismatches, _last_ok_tick, _applied_count])
	sync_report.emit(last_sync.duplicate(true))
	if _client_link_ok():
		_rpc_out(&"_rpc_hash_report", [tick, client_hash, _applied_count, _late_count], 1)


func _record_sync(report: Dictionary) -> void:
	var entry: Dictionary = {
		"tick": int(report.get("tick", 0)),
		"host_hash": int(report.get("host_hash", 0)),
		"client_hash": int(report.get("client_hash", 0)),
		"ok": bool(report.get("ok", false)),
		"commands_processed": int(report.get("commands_processed", 0)),
	}
	var replaced: bool = false
	for i: int in range(sync_history.size()):
		if int(sync_history[i].get("tick", -1)) == int(entry.get("tick", -2)):
			sync_history[i] = entry
			replaced = true
			break
	if not replaced:
		sync_history.append(entry)


# ================================================================ RPC: лобби и старт

@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(payload: Dictionary) -> void:
	if mode != MODE_HOST or game_active:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		return
	if int(payload.get("protocol", 0)) != PROTOCOL_VERSION:
		_rpc_out(&"_rpc_reject", ["Несовместимая версия протокола (нужна %d)" % PROTOCOL_VERSION], sender)
		return
	var pid: int = int(_peer_to_player[sender])
	var p: LobbyPlayer = lobby.get_player(pid) if lobby != null else null
	if p == null:
		return
	p.nickname = _clean_nickname(String(payload.get("nickname", "Игрок")))
	var fac: String = String(payload.get("faction", ""))
	if fac != "":
		p.faction = fac
	p.ready = true
	p.local = false
	print("NET_HELLO peer=%d player=%d nickname=%s faction=%s" % [sender, pid, p.nickname, p.faction])
	_rpc_out(&"_rpc_welcome", [pid], sender)
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_ready_request(ready: bool) -> void:
	if mode != MODE_HOST or game_active or lobby == null:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		return
	lobby.set_ready(int(_peer_to_player[sender]), ready)
	_broadcast_lobby()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_faction_request(faction: String) -> void:
	if mode != MODE_HOST or game_active or lobby == null:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		return
	if faction == "" or not GameData.get_instance().faction_ids().has(faction):
		return
	lobby.set_faction(int(_peer_to_player[sender]), faction)
	_broadcast_lobby()


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(player_id: int) -> void:
	if mode != MODE_CLIENT:
		return
	local_player_id = player_id
	_mark_local_flags()
	print("NET_WELCOME local_player_id=%d" % local_player_id)
	emit_signal("connected", 1)


@rpc("authority", "call_remote", "reliable")
func _rpc_reject(reason: String) -> void:
	if mode != MODE_CLIENT:
		return
	print("NET_REJECTED reason=%s" % reason)
	_closing = true
	_teardown_peer()
	_closing = false
	mode = MODE_OFF
	_fail(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_lobby_snapshot(snapshot: Dictionary) -> void:
	if mode != MODE_CLIENT or game_active:
		return
	lobby = LobbyState.from_dict(snapshot)
	_mark_local_flags()
	_set_status("lobby", "В лобби: игроков %d" % (lobby.count() if lobby != null else 0))
	print("NET_LOBBY_SNAPSHOT role=client players=%d local_id=%d" % [lobby.count() if lobby != null else 0, local_player_id])
	lobby_updated.emit(snapshot)


@rpc("authority", "call_remote", "reliable")
func _rpc_start_game(packet: Dictionary) -> void:
	if mode != MODE_CLIENT:
		return
	if game_active:
		return
	if int(packet.get("protocol", 0)) != PROTOCOL_VERSION:
		_fail("Несовместимая версия протокола хоста (нужна %d)" % PROTOCOL_VERSION)
		return
	reset_sync_state()
	game_start_packet = packet.duplicate(true)
	game_active = true
	_host_tick = int(packet.get("start_tick", 0))
	var raw_lobby: Dictionary = packet.get("lobby", {}) as Dictionary
	if not raw_lobby.is_empty():
		lobby = LobbyState.from_dict(raw_lobby)
		_mark_local_flags()
	_set_status("playing", "Партия запущена хостом")
	print("NET_START role=client seed=%d players=%d" % [int(packet.get("seed", 0)), lobby.count() if lobby != null else 0])
	emit_signal("game_started", packet.duplicate(true))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready() -> void:
	if mode != MODE_HOST or not game_active:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		return
	client_ready = true
	print("NET_CLIENT_READY peer=%d player=%d" % [sender, int(_peer_to_player[sender])])


# ================================================================ RPC: команды, тики, хеши

@rpc("any_peer", "call_remote", "reliable")
func _rpc_command_request(raw: Dictionary) -> void:
	if mode != MODE_HOST or not game_active:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		print("NET_WARN command from unknown peer=%d ignored" % sender)
		return
	var cmd: Command = Command.from_dict(raw)
	if cmd == null or not is_command_allowed(cmd.type):
		print("NET_WARN invalid command from peer=%d type=%s ignored" % [sender, cmd.type if cmd != null else "?"])
		return
	# issued_tick/execute_tick/seq/player клиента игнорируются — назначает хост.
	_accept_host_command(cmd, "client:%d" % sender)


@rpc("authority", "call_remote", "reliable")
func _rpc_command_accepted(payload: Dictionary, accept_tick: int) -> void:
	if mode != MODE_CLIENT or not game_active:
		return
	var cmd: Command = Command.from_dict(payload)
	if cmd == null:
		return
	_staged.append({"command": payload, "accept_tick": accept_tick})
	_accepted_received += 1
	accepted_trace.append({
		"seq": cmd.seq,
		"type": cmd.type,
		"player": cmd.player,
		"accept_tick": accept_tick,
		"execute_tick": cmd.execute_tick,
	})
	print("NET_CMD_RECEIVED role=client seq=%d type=%s accept_tick=%d exec_tick=%d" % [
		cmd.seq, cmd.type, accept_tick, cmd.execute_tick])
	command_accepted.emit(cmd.seq)


@rpc("authority", "call_remote", "reliable")
func _rpc_tick_done(tick: int) -> void:
	if mode != MODE_CLIENT or not game_active:
		return
	_host_tick = maxi(_host_tick, tick)
	if tick % 10 == 0:
		print("NET_TICK_DONE tick=%d" % tick)


@rpc("authority", "call_remote", "reliable")
func _rpc_state_hash(tick: int, host_hash: int) -> void:
	if mode != MODE_CLIENT or not game_active:
		return
	_host_hashes[tick] = host_hash
	if _pending_client_hashes.has(tick):
		var ch: int = int(_pending_client_hashes[tick])
		_pending_client_hashes.erase(tick)
		_client_compare_hash(tick, ch)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_hash_report(tick: int, client_hash: int, client_applied: int, client_late: int) -> void:
	if mode != MODE_HOST or not game_active:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not _peer_to_player.has(sender):
		return
	var has_host: bool = _host_hashes.has(tick)
	var host_hash: int = int(_host_hashes.get(tick, 0))
	var ok: bool = has_host and host_hash == client_hash
	if ok:
		_last_ok_tick = maxi(_last_ok_tick, tick)
	else:
		_mismatches += 1
		print("NET_SYNC_MISMATCH role=host tick=%d host_hash=%d client_hash=%d" % [tick, host_hash, client_hash])
	last_sync = {
		"tick": tick,
		"host_hash": host_hash,
		"client_hash": client_hash,
		"ok": ok,
		"mismatches": _mismatches,
		"last_ok_tick": _last_ok_tick,
		"commands_processed": _applied_count,
		"client_commands_processed": client_applied,
		"accepted_commands": _accepted_count,
		"late_commands": _late_count,
		"client_late_commands": client_late,
	}
	# В историю пишем счётчик, который видел клиент на этом тике — тогда история
	# сверок у хоста и клиента полностью совпадает (важно для диагностики).
	var hist: Dictionary = last_sync.duplicate(true)
	hist["commands_processed"] = client_applied
	_record_sync(hist)
	_last_hash_report_ms = Time.get_ticks_msec()
	print("NET_SYNC role=host tick=%d host_hash=%d client_hash=%d ok=%s mismatches=%d last_ok_tick=%d commands_processed=%d client_commands_processed=%d" % [
		tick, host_hash, client_hash, str(ok), _mismatches, _last_ok_tick, _applied_count, client_applied])
	sync_report.emit(last_sync.duplicate(true))


# ================================================================ Сетевые события ENet

func _on_peer_connected(peer_id: int) -> void:
	if mode != MODE_HOST:
		return
	if game_active:
		_rpc_out(&"_rpc_reject", ["Игра уже идёт — late-join не поддерживается"], peer_id)
		return
	if lobby == null or lobby.count() >= MAX_PLAYERS:
		_rpc_out(&"_rpc_reject", ["Лобби заполнено (%d игроков)" % MAX_PLAYERS], peer_id)
		return
	# Фракция по умолчанию — первая из данных; клиент пришлёт свою в hello.
	var fac: String = "human"
	var fids: Array[String] = GameData.get_instance().faction_ids()
	if not fids.is_empty():
		fac = fids[0]
	var p: LobbyPlayer = lobby.add_player("Игрок %d" % (lobby.count() + 1), fac, false, false)
	if p == null:
		_rpc_out(&"_rpc_reject", ["Лобби заполнено"], peer_id)
		return
	p.ready = false
	_peer_to_player[peer_id] = p.id
	_player_to_peer[p.id] = peer_id
	print("NET_PEER_CONNECTED peer=%d player=%d" % [peer_id, p.id])
	# Снапшот рассылаем после _rpc_hello: тогда клиент уже знает свой local_player_id
	# (welcome приходит раньше снапшота), а ник/фракция/ready уже настоящие.
	# Если клиент не пришлёт hello (несовместимый/зависший) — в лобби он не появится.


func _on_peer_disconnected(peer_id: int) -> void:
	if mode != MODE_HOST or _closing:
		return
	if not _peer_to_player.has(peer_id):
		return
	var pid: int = int(_peer_to_player[peer_id])
	print("NET_PEER_DISCONNECTED peer=%d player=%d game_active=%s" % [peer_id, pid, str(game_active)])
	if game_active:
		# Реконнект/миграция хоста не поддерживаются: партия завершается.
		_set_status("ended", "Игрок отключился")
		disconnected.emit("Игрок отключился")
		return
	_peer_to_player.erase(peer_id)
	_player_to_peer.erase(pid)
	if lobby != null:
		lobby.remove_player(pid)
	_broadcast_lobby()


func _on_connected_to_server() -> void:
	if mode != MODE_CLIENT:
		return
	_set_status("handshake", "Соединение установлено, ждём лобби…")
	print("NET_CONNECTED_TO_SERVER peer=%d" % multiplayer.get_unique_id())
	_rpc_out(&"_rpc_hello", [{
		"nickname": local_nickname,
		"faction": local_faction,
		"protocol": PROTOCOL_VERSION,
		"version": BUILD_VERSION,
	}], 1)


func _on_connection_failed() -> void:
	if mode != MODE_CLIENT or _closing:
		return
	print("NET_CONNECTION_FAILED address=%s port=%d" % [address, port])
	_outbox.clear()
	_closing = true
	_teardown_peer()
	_closing = false
	mode = MODE_OFF
	_fail("Не удалось подключиться к %s:%d (хост недоступен)" % [address, port])


func _on_server_disconnected() -> void:
	if mode != MODE_CLIENT or _closing:
		return
	print("NET_SERVER_DISCONNECTED")
	_outbox.clear()
	# Без хоста тикать нельзя: сбрасываем разрешённый тик, чтобы клиент замер
	# (догоняющей синхронизации/миграции хоста нет — это осознанное ограничение).
	_host_tick = -1
	_set_status("disconnected", "Соединение с хостом потеряно")
	disconnected.emit("Соединение с хостом потеряно")


func _client_link_ok() -> bool:
	if mode != MODE_CLIENT or _peer == null:
		return false
	return _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


# ================================================================ Внутренние помощники

func _next_lobby_init() -> void:
	lobby = LobbyState.new()
	var p: LobbyPlayer = lobby.add_player(local_nickname, local_faction, true, true)
	p.ready = true
	local_player_id = p.id
	_peer_to_player.clear()
	_player_to_peer.clear()
	_peer_to_player[1] = p.id
	_player_to_peer[p.id] = 1
	lobby_updated.emit(lobby.to_dict())


func _mark_local_flags() -> void:
	if lobby == null:
		return
	for p: LobbyPlayer in lobby.players:
		p.local = p.id == local_player_id


func _broadcast_lobby() -> void:
	if lobby == null:
		return
	var snap: Dictionary = lobby.to_dict()
	if mode == MODE_HOST and _has_clients():
		_rpc_out(&"_rpc_lobby_snapshot", [snap])
	lobby_updated.emit(snap)


func _has_clients() -> bool:
	if mode != MODE_HOST or multiplayer == null:
		return false
	return multiplayer.get_peers().size() > 0


func _teardown_peer() -> void:
	# В тестах (`--script`) автозагрузка может существовать ещё вне дерева —
	# тогда multiplayer == null и закрывать нечего.
	if multiplayer == null:
		_peer = null
		return
	var old: MultiplayerPeer = multiplayer.multiplayer_peer
	if old != null and old is ENetMultiplayerPeer:
		(old as ENetMultiplayerPeer).close()
	multiplayer.multiplayer_peer = null
	_peer = null


func _set_status(new_status: String, detail: String = "") -> void:
	status = new_status
	status_changed.emit(new_status, detail)


func _fail(message: String) -> void:
	error_text = message
	_set_status("error", message)
	print("NET_ERROR %s" % message)
	error.emit(message)


func _clean_nickname(raw: String) -> String:
	var n: String = GameSettings.sanitize_nickname(raw)
	if n == "":
		n = "Игрок"
	return n
