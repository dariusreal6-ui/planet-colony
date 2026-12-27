extends SceneTree
## Двухпроцессный ENet-смоук (этап 7): запускает НАСТОЯЩИЕ два процесса игры —
## хост-сервер и клиент на 127.0.0.1 — и проверяет реальную синхронизацию.
##
## Запуск (из корня проекта; логи и summary пишутся ВНЕ репозитория):
##   godot --headless --path . --script res://tools/mp_two_process.gd -- --port=7777 --out=%TEMP%\pc_net
## Опции: --port=7777  --seed=20261225  --out=<dir>  --exe=<godot.exe>  --timeout=90
##
## Что делает:
##  1. host:  <exe> --headless --path <project> --log-file <out>/host.log -- --mp-host --mp-test --mp-port=N
##  2. ждёт в логе хоста NET_HOST (сервер поднят), затем запускает
##     client: <exe> --headless --path <project> --log-file <out>/client.log -- --mp-join=127.0.0.1 --mp-test --mp-port=N
##  3. ждёт завершения обоих (таймаут), читает MP_RESULT {json} из логов и сверяет:
##     лобби (2 игрока), общий seed, 4 команды (2 хоста + 2 клиента) приняты и применены
##     у обоих, одинаковый command_trace, одинаковые state_hashes на тиках 10..90,
##     sync_history и last_sync (ok=true, mismatches=0), отсутствие SCRIPT ERROR.
##  4. пишет <out>/summary.json и <out>/summary.txt; код возврата 0/1.
##
## Не является частью run_tests.gd: полный прогон run_tests.gd — отдельно.

const END_TICK: int = 90

var _port: int = 7777
var _seed: int = 20261225
var _out_dir: String = ""
var _exe: String = ""
var _timeout_sec: float = 90.0
## Искусственная задержка RPC в одну сторону на КАЖДОМ процессе (мс; RTT ≈ 2×).
var _latency_ms: int = 0
var _checks: Array[Dictionary] = []
var _summary: Dictionary = {}


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--seed="):
			_seed = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--exe="):
			_exe = arg.trim_prefix("--exe=")
		elif arg.begins_with("--timeout="):
			_timeout_sec = float(arg.trim_prefix("--timeout="))
		elif arg.begins_with("--latency="):
			_latency_ms = int(arg.trim_prefix("--latency="))
	if _exe == "":
		_exe = OS.get_executable_path()
	if _out_dir == "":
		_out_dir = OS.get_environment("TEMP").path_join("planet_colony_net_%d" % int(Time.get_unix_time_from_system()))
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var host_log: String = _out_dir.path_join("host.log")
	var client_log: String = _out_dir.path_join("client.log")
	if FileAccess.file_exists(host_log):
		DirAccess.remove_absolute(host_log)
	if FileAccess.file_exists(client_log):
		DirAccess.remove_absolute(client_log)
	var project_dir: String = ProjectSettings.globalize_path("res://").trim_suffix("/").trim_suffix("\\")
	print("MP_SMOKE start port=%d seed=%d latency_one_way_ms=%d exe=%s" % [_port, _seed, _latency_ms, _exe])
	print("MP_SMOKE project=%s" % project_dir)
	print("MP_SMOKE out=%s" % _out_dir)

	# --- 1. Хост ---
	var host_args: PackedStringArray = PackedStringArray([
		"--headless", "--path", project_dir, "--log-file", host_log, "--",
		"--mp-host", "--mp-test", "--mp-port=%d" % _port, "--mp-seed=%d" % _seed,
		"--mp-latency=%d" % _latency_ms,
	])
	var host_pid: int = OS.create_process(_exe, host_args)
	if host_pid <= 0:
		print("MP_SMOKE FAIL: не удалось запустить процесс хоста")
		quit(1)
		return
	print("MP_SMOKE host_pid=%d" % host_pid)
	# Ждём, пока хост откроет порт (или упадёт / успеет завершиться).
	var wait_start: int = Time.get_ticks_msec()
	var htext: String = ""
	while Time.get_ticks_msec() - wait_start < 15000:
		htext = _read_log(host_log)
		if htext.find("NET_HOST") >= 0 or htext.find("MP_RESULT") >= 0 or htext.find("MP_ERROR") >= 0:
			break
		if not OS.is_process_running(host_pid):
			break
		OS.delay_msec(100)
	if not OS.is_process_running(host_pid):
		print("MP_SMOKE FAIL: хост завершился до подключения клиента; лог: %s" % host_log)
		print(htext)
		quit(1)
		return

	# --- 2. Клиент ---
	var client_args: PackedStringArray = PackedStringArray([
		"--headless", "--path", project_dir, "--log-file", client_log, "--",
		"--mp-join=127.0.0.1", "--mp-test", "--mp-port=%d" % _port, "--mp-seed=%d" % _seed,
		"--mp-latency=%d" % _latency_ms,
	])
	var client_pid: int = OS.create_process(_exe, client_args)
	if client_pid <= 0:
		print("MP_SMOKE FAIL: не удалось запустить процесс клиента")
		OS.kill(host_pid)
		quit(1)
		return
	print("MP_SMOKE client_pid=%d" % client_pid)

	# --- 3. Ждём завершения обоих ---
	var started: int = Time.get_ticks_msec()
	var timed_out: bool = false
	while true:
		var h_alive: bool = OS.is_process_running(host_pid)
		var c_alive: bool = OS.is_process_running(client_pid)
		if not h_alive and not c_alive:
			break
		if float(Time.get_ticks_msec() - started) / 1000.0 > _timeout_sec:
			timed_out = true
			break
		OS.delay_msec(120)
	if timed_out:
		print("MP_SMOKE TIMEOUT (%.0f c): убиваю процессы" % _timeout_sec)
		if OS.is_process_running(host_pid):
			OS.kill(host_pid)
		if OS.is_process_running(client_pid):
			OS.kill(client_pid)
		OS.delay_msec(500)
	var elapsed: float = float(Time.get_ticks_msec() - started) / 1000.0
	var host_exit: int = OS.get_process_exit_code(host_pid)
	var client_exit: int = OS.get_process_exit_code(client_pid)
	var host_text: String = _read_log(host_log)
	var client_text: String = _read_log(client_log)

	# --- 4. Разбор MP_RESULT и проверки ---
	var host_res: Dictionary = _parse_result(host_text)
	var client_res: Dictionary = _parse_result(client_text)
	print("")
	print("MP_SMOKE exit codes: host=%d client=%d, elapsed=%.1f s, timeout=%s" % [
		host_exit, client_exit, elapsed, str(timed_out)])
	print("MP_SMOKE host.log=%s (%d bytes)" % [host_log, host_text.length()])
	print("MP_SMOKE client.log=%s (%d bytes)" % [client_log, client_text.length()])

	_check(not timed_out, "оба процесса завершились без таймаута")
	_check(host_exit == 0, "хост завершился с кодом 0 (получено %d)" % host_exit)
	_check(client_exit == 0, "клиент завершился с кодом 0 (получено %d)" % client_exit)
	_check(not host_res.is_empty(), "хост напечатал MP_RESULT")
	_check(not client_res.is_empty(), "клиент напечатал MP_RESULT")
	_check(host_text.find("NET_LATENCY one_way_ms=%d" % _latency_ms) >= 0 and client_text.find("NET_LATENCY one_way_ms=%d" % _latency_ms) >= 0,
		"искусственная задержка включена на обоих: one-way %d мс (RTT ~%d мс)" % [_latency_ms, _latency_ms * 2])
	_check(host_text.find("SCRIPT ERROR") < 0, "в логе хоста нет SCRIPT ERROR")
	_check(client_text.find("SCRIPT ERROR") < 0, "в логе клиента нет SCRIPT ERROR")
	_check(host_text.find("MP_ERROR") < 0 and client_text.find("MP_ERROR") < 0, "нет MP_ERROR")

	if not host_res.is_empty() and not client_res.is_empty():
		_check(str(host_res.get("role", "")) == "host", "MP_RESULT хоста: role=host")
		_check(str(client_res.get("role", "")) == "client", "MP_RESULT клиента: role=client")
		_check(bool(host_res.get("ok", false)), "хост: ok=true (%s)" % str(host_res.get("reason", "")))
		_check(bool(client_res.get("ok", false)), "клиент: ok=true (%s)" % str(client_res.get("reason", "")))
		_check(int(host_res.get("seed", -1)) == _seed and int(client_res.get("seed", -1)) == _seed,
			"одинаковый seed=%d у обоих" % _seed)

		# --- лобби и роли ---
		var hp: Array = host_res.get("lobby_players", []) as Array
		var cp: Array = client_res.get("lobby_players", []) as Array
		_check(hp.size() == 2, "в лобби хоста 2 игрока (получено %d)" % hp.size())
		_check(cp.size() == 2, "в лобби клиента 2 игрока (получено %d)" % cp.size())
		_check(int(host_res.get("local_player_id", 0)) == 1, "хост: local_player_id=1")
		_check(int(client_res.get("local_player_id", 0)) == 2, "клиент: local_player_id=2")
		var ids_h: Array = []
		var ids_c: Array = []
		var host_is_host: bool = false
		var client_is_remote: bool = false
		for p: Variant in hp:
			var pd: Dictionary = p as Dictionary
			ids_h.append(int(pd.get("id", 0)))
			if int(pd.get("id", 0)) == 1 and bool(pd.get("is_host", false)):
				host_is_host = true
		for p: Variant in cp:
			var pd2: Dictionary = p as Dictionary
			ids_c.append(int(pd2.get("id", 0)))
			if int(pd2.get("id", 0)) == 2 and not bool(pd2.get("is_host", false)):
				client_is_remote = true
		_check(ids_h == [1, 2] and ids_c == [1, 2], "лобби: игроки [1,2] у обоих")
		_check(host_is_host and client_is_remote, "лобби: id=1 — хост, id=2 — клиент")
		# host клиент видит себя local, хост — себя local (флаги local не сравниваем между процессами)
		var names_h: Array = []
		var names_c: Array = []
		for p: Variant in hp:
			names_h.append(String((p as Dictionary).get("nickname", "")))
		for p: Variant in cp:
			names_c.append(String((p as Dictionary).get("nickname", "")))
		_check(names_h == names_c and names_h.size() == 2 and String(names_h[0]) != "" and String(names_h[1]) != "",
			"лобби: одинаковые ники у обоих (%s)" % str(names_h))

		# --- команды ---
		_check(int(host_res.get("commands_accepted", 0)) == 4, "хост принял 4 команды (получено %d)" % int(host_res.get("commands_accepted", 0)))
		_check(int(host_res.get("commands_applied", 0)) == 4, "хост применил 4 команды (получено %d)" % int(host_res.get("commands_applied", 0)))
		_check(int(client_res.get("commands_accepted", 0)) == 4, "клиент получил 4 принятые команды (получено %d)" % int(client_res.get("commands_accepted", 0)))
		_check(int(client_res.get("commands_applied", 0)) == 4, "клиент применил 4 команды (получено %d)" % int(client_res.get("commands_applied", 0)))
		_check(int(host_res.get("commands_sent", 0)) == 2, "хост отправил 2 свои команды")
		_check(int(client_res.get("commands_sent", 0)) == 2, "клиент отправил 2 свои команды")

		var ht: Array = host_res.get("command_trace", []) as Array
		var ct: Array = client_res.get("command_trace", []) as Array
		_check(ht.size() == 4 and ct.size() == 4, "command_trace: по 4 применённые команды у обоих")
		_check(JSON.stringify(ht) == JSON.stringify(ct), "command_trace идентичен у хоста и клиента (тик/seq/результат)")
		var all_ok: bool = true
		var types: Array = []
		for e: Variant in ht:
			var ed: Dictionary = e as Dictionary
			if not bool(ed.get("ok", false)):
				all_ok = false
			types.append(String(ed.get("type", "")))
		_check(all_ok, "все 4 команды выполнены успешно (ok=true) на хосте")
		_check(types.has("set_priority") and types.has("move") and types.has("time_control"),
			"типы команд: SET_PRIORITY + MOVE + TIME_CONTROL (%s)" % str(types))
		_check(types.count("set_priority") == 2 and types.count("move") == 1 and types.count("time_control") == 1,
			"состав: 2×set_priority, 1×move, 1×time_control")
		var hat: Array = host_res.get("accepted_trace", []) as Array
		var cat: Array = client_res.get("accepted_trace", []) as Array
		_check(JSON.stringify(hat) == JSON.stringify(cat), "accepted_trace идентичен у обоих (seq/тики)")
		_check(hat.size() == 4, "accepted_trace: 4 записи")
		# Проверяем, что команды клиента реально дошли до хоста и попали в его trace с client-origin
		var has_client_accept: bool = false
		for e: Variant in hat:
			var ed2: Dictionary = e as Dictionary
			if int(ed2.get("seq", 0)) >= 3:
				has_client_accept = true
		_check(has_client_accept, "команды клиента (seq 3,4) приняты хостом и разосланы")
		var trace_h: Array = host_res.get("command_trace", []) as Array
		var moved: bool = false
		for e: Variant in trace_h:
			var td: Dictionary = e as Dictionary
			if String(td.get("type", "")) == "move" and int((td.get("result", {}) as Dictionary).get("moved", 0)) == 1:
				moved = true
		_check(moved, "MOVE клиента применён: moved=1")
		var prio_ok: int = 0
		for e: Variant in trace_h:
			var td2: Dictionary = e as Dictionary
			if String(td2.get("type", "")) == "set_priority" and bool(td2.get("ok", false)):
				prio_ok += 1
		_check(prio_ok == 2, "оба SET_PRIORITY применены (2 шт.)")

		# --- хеши и сверка ---
		var hh: Dictionary = host_res.get("state_hashes", {}) as Dictionary
		var ch: Dictionary = client_res.get("state_hashes", {}) as Dictionary
		_check(JSON.stringify(hh) == JSON.stringify(ch), "state_hashes (тики 10..90) идентичны у обоих")
		_check(hh.size() >= 9, "не менее 9 контрольных точек state_hash (получено %d)" % hh.size())
		var hashes_ok: bool = true
		for t: int in range(10, END_TICK + 1, 10):
			var key: String = str(t)
			if not hh.has(key) or not ch.has(key) or int(hh[key]) != int(ch[key]):
				hashes_ok = false
		_check(hashes_ok, "state_hash совпал на каждом тике 10,20,…,90")
		_check(int(hh.get(str(END_TICK), 0)) != 0, "финальный state_hash на тике %d ненулевой" % END_TICK)

		var hsh: Array = host_res.get("sync_history", []) as Array
		var csh: Array = client_res.get("sync_history", []) as Array
		_check(JSON.stringify(hsh) == JSON.stringify(csh), "sync_history идентична у обоих")
		_check(hsh.size() >= 9, "sync_history: не менее 9 успешных сверок (получено %d)" % hsh.size())
		var sync_all_ok: bool = true
		var sync_ticks: Array = []
		for e: Variant in hsh:
			var sd: Dictionary = e as Dictionary
			sync_ticks.append(int(sd.get("tick", 0)))
			if not bool(sd.get("ok", false)) or int(sd.get("host_hash", 0)) != int(sd.get("client_hash", -1)):
				sync_all_ok = false
			if int(sd.get("host_hash", 0)) != int(ch.get(str(int(sd.get("tick", 0))), 0)):
				sync_all_ok = false
		_check(sync_all_ok, "все сверки ok=true, host_hash=client_hash=локальный hash тика")
		_check(sync_ticks.has(END_TICK), "есть сверка на финальном тике %d" % END_TICK)

		var hsl: Dictionary = host_res.get("last_sync", {}) as Dictionary
		var csl: Dictionary = client_res.get("last_sync", {}) as Dictionary
		var last_common: bool = true
		for k: String in ["tick", "host_hash", "client_hash", "ok", "mismatches", "last_ok_tick", "commands_processed", "accepted_commands", "late_commands"]:
			if not hsl.has(k) or not csl.has(k) or hsl[k] != csl[k]:
				last_common = false
				print("MP_SMOKE last_sync diff key=%s host=%s client=%s" % [k, str(hsl.get(k)), str(csl.get(k))])
		_check(last_common, "last_sync хоста и клиента совпадают по общим полям")
		_check(int(hsl.get("tick", -1)) == END_TICK, "last_sync.tick=%d у хоста" % END_TICK)
		_check(int(csl.get("tick", -1)) == END_TICK, "last_sync.tick=%d у клиента" % END_TICK)
		_check(bool(hsl.get("ok", false)) and bool(csl.get("ok", false)), "sync.ok=true у обоих")
		_check(int(hsl.get("mismatches", -1)) == 0 and int(csl.get("mismatches", -1)) == 0, "mismatches=0 у обоих")
		_check(int(hsl.get("last_ok_tick", -1)) == END_TICK and int(csl.get("last_ok_tick", -1)) == END_TICK,
			"last_ok_tick=%d у обоих" % END_TICK)
		_check(int(hsl.get("host_hash", 0)) == int(csl.get("host_hash", 0)) and int(hsl.get("host_hash", 0)) == int(hsl.get("client_hash", -1)),
			"last_sync: host_hash == client_hash == %d" % int(hsl.get("host_hash", 0)))
		_check(int(hsl.get("commands_processed", 0)) == 4 and int(csl.get("commands_processed", 0)) == 4,
			"commands_processed=4 у обоих")
		_check(int(host_res.get("mismatches", -1)) == 0 and int(host_res.get("late_commands", -1)) == 0,
			"хост: mismatches=0, late_commands=0")
		_check(int(client_res.get("mismatches", -1)) == 0 and int(client_res.get("late_commands", -1)) == 0,
			"клиент: mismatches=0, late_commands=0")
		_check(host_text.find("NET_SYNC_MISMATCH") < 0 and client_text.find("NET_SYNC_MISMATCH") < 0,
			"в логах нет NET_SYNC_MISMATCH")
		_check(host_text.find("NET_CLIENT_READY") >= 0 and client_text.find("NET_CLIENT_READY_SENT") >= 0,
			"клиент подтвердил готовность (client_ready) и хост её получил")
		_check(host_text.find("NET_CMD_ACCEPTED") >= 0 and client_text.find("NET_CMD_IMPORT") >= 0,
			"реальные сетевые RPC: NET_CMD_ACCEPTED у хоста, NET_CMD_IMPORT у клиента")
		_check(host_text.find("NET_SYNC role=client") < 0 and client_text.find("NET_SYNC role=host") < 0,
			"роли в логах не перепутаны (хост/клиент)")

		_summary = {
			"port": _port,
			"seed": _seed,
			"end_tick": END_TICK,
			"latency_one_way_ms": _latency_ms,
			"elapsed_sec": elapsed,
			"host_exit": host_exit,
			"client_exit": client_exit,
			"host_log": host_log,
			"client_log": client_log,
			"host": host_res,
			"client": client_res,
			"checks": _checks,
		}

	var failed: int = 0
	for c: Dictionary in _checks:
		if not bool(c.get("ok", false)):
			failed += 1
	print("")
	print("MP_SMOKE checks: %d passed, %d failed" % [_checks.size() - failed, failed])
	for c: Dictionary in _checks:
		if not bool(c.get("ok", false)):
			print("  FAIL: " + String(c.get("name", "")))
	var all_ok: bool = failed == 0 and not _summary.is_empty()
	if not _summary.is_empty():
		_summary["failed"] = failed
		_summary["ok"] = all_ok
		_write_summary()
	print("MP_SMOKE RESULT: %s" % ("PASS" if all_ok else "FAIL"))
	quit(0 if all_ok else 1)


func _check(cond: bool, name: String) -> void:
	_checks.append({"name": name, "ok": cond})
	if not cond:
		print("  [FAIL] " + name)


func _read_log(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text: String = f.get_as_text()
	f.close()
	return text


func _parse_result(log_text: String) -> Dictionary:
	var found: Dictionary = {}
	for line: String in log_text.split("\n"):
		var s: String = line.strip_edges()
		if s.begins_with("MP_RESULT "):
			var raw: String = s.trim_prefix("MP_RESULT ").strip_edges()
			var parsed: Variant = JSON.parse_string(raw)
			if parsed is Dictionary:
				found = parsed as Dictionary
	return found


func _write_summary() -> void:
	var json_path: String = _out_dir.path_join("summary.json")
	var jf: FileAccess = FileAccess.open(json_path, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(_summary, "  "))
		jf.close()
	var lines: Array[String] = []
	lines.append("Planet Colony — two-process ENet smoke")
	lines.append("port=%d seed=%d end_tick=%d latency_one_way_ms=%d elapsed=%.1fs" % [_port, _seed, END_TICK, _latency_ms, float(_summary.get("elapsed_sec", 0.0))])
	lines.append("host_exit=%s client_exit=%s" % [str(_summary.get("host_exit", "?")), str(_summary.get("client_exit", "?"))])
	lines.append("host_log=%s" % str(_summary.get("host_log", "")))
	lines.append("client_log=%s" % str(_summary.get("client_log", "")))
	lines.append("checks=%d failed=%d ok=%s" % [_checks.size(), int(_summary.get("failed", -1)), str(_summary.get("ok", false))])
	lines.append("")
	for c: Dictionary in _checks:
		lines.append("%s %s" % ["[OK]  " if bool(c.get("ok", false)) else "[FAIL]", String(c.get("name", ""))])
	var host: Dictionary = _summary.get("host", {}) as Dictionary
	var client: Dictionary = _summary.get("client", {}) as Dictionary
	if not host.is_empty() and not client.is_empty():
		lines.append("")
		lines.append("state_hash / sync per hash tick:")
		var hh: Dictionary = host.get("state_hashes", {}) as Dictionary
		var ch: Dictionary = client.get("state_hashes", {}) as Dictionary
		for t: int in range(10, END_TICK + 1, 10):
			var key: String = str(t)
			lines.append("  tick %d: host=%s client=%s %s" % [t, str(hh.get(key, "-")), str(ch.get(key, "-")), "OK" if hh.get(key, "?") == ch.get(key, "!") else "MISMATCH"])
		lines.append("")
		lines.append("commands (host command_trace):")
		for e: Variant in (host.get("command_trace", []) as Array):
			var ed: Dictionary = e as Dictionary
			lines.append("  seq=%d type=%s tick=%d exec_tick=%d ok=%s result=%s" % [
				int(ed.get("seq", 0)), String(ed.get("type", "")), int(ed.get("tick", 0)),
				int(ed.get("execute_tick", 0)), str(ed.get("ok", false)), JSON.stringify(ed.get("result", {}))])
		lines.append("")
		lines.append("last_sync host:   " + JSON.stringify(host.get("last_sync", {})))
		lines.append("last_sync client: " + JSON.stringify(client.get("last_sync", {})))
	var txt_path: String = _out_dir.path_join("summary.txt")
	var tf: FileAccess = FileAccess.open(txt_path, FileAccess.WRITE)
	if tf != null:
		tf.store_string("\n".join(lines) + "\n")
		tf.close()
	print("MP_SMOKE summary: %s" % txt_path)
	print("MP_SMOKE summary: %s" % json_path)
