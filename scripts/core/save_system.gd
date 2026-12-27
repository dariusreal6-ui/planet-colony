class_name SaveSystem
extends RefCounted
## Локальные сохранения игры (без сети/аккаунтов): user://saves/<имя>.sav + index.json.
## Формат файла — Godot Variant (var_to_bytes), поэтому Vector2i/типизированные массивы
## сохраняются как есть; JSON используется только для индекса (кэш метаданных для UI).
##
## API (static):
##   save_game(name, session, meta={}) -> {ok, reason, name, path, meta, saved_at, size}
##   load_game(name, data=null) -> GameSession | null; причина ошибки — SaveSystem.last_error
##   list_saves() -> Array[Dictionary] (новые первыми)
##   delete_save(name) -> bool, save_exists(name) -> bool, read_save_meta(name) -> Dictionary
##   quick_save(session, meta={}), autosave(session, meta={})
##   sanitize_name(raw) -> String, get_saves_dir(), set_saves_dir(path) (для тестов/портативности)
##
## Сохранение атомарное: пишем <name>.sav.tmp, затем rename на <name>.sav.
## Перезапись тем же именем разрешена (created_at берётся из старого сейва).
## Полнота: WorldSerializer.to_dict(world) + аккумуляторы систем (GameSession.sim_state_to_dict),
## сохранённые мета: seed, tick, colonists, sector_count, map_size, game_settings, start_setup,
## slots, created_at, saved_at, version, game_version, state_hash (проверка целостности).

const FORMAT: String = "planet-colony-save"
const FORMAT_VERSION: int = 1
const DEFAULT_SAVES_DIR: String = "user://saves"
const INDEX_FILE: String = "index.json"
const SAVE_EXT: String = ".sav"

## Причина последней ошибки load/save/delete ("" — успех). Для UI.
static var last_error: String = ""
static var _saves_dir_override: String = ""
static var _last_read_error: String = ""


static func get_saves_dir() -> String:
	return _saves_dir_override if _saves_dir_override != "" else DEFAULT_SAVES_DIR


## Переопределить папку сохранений (тесты/портативный режим). Пустая строка — сброс.
static func set_saves_dir(path: String) -> void:
	_saves_dir_override = path


static func reset_saves_dir() -> void:
	_saves_dir_override = ""


static func get_save_path(save_name: String) -> String:
	var n: String = sanitize_name(save_name)
	if n == "":
		return ""
	return get_saves_dir().path_join(n + SAVE_EXT)


# ---------------------------------------------------------------- Имена

## Санитайз имени сохранения: убирает запрещённые в файловой системе символы,
## сохраняет кириллицу/пробелы/дефисы; пустое/недопустимое → "".
static func sanitize_name(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s == "":
		return ""
	var bad: String = "<>:\"/\\|?*"
	var out: String = ""
	for i: int in range(s.length()):
		var ch: String = s.substr(i, 1)
		var code: int = ch.unicode_at(0)
		if code < 32 or bad.find(ch) >= 0:
			out += "_"
		else:
			out += ch
	out = out.strip_edges()
	# Windows не любит точки/пробелы в конце и зарезервированные имена устройств.
	while out.ends_with(".") or out.ends_with(" "):
		out = out.substr(0, out.length() - 1)
	if out == "" or out == "." or out == "..":
		return ""
	if out.length() > 64:
		out = out.substr(0, 64).strip_edges()
		if out == "":
			return ""
	var upper: String = out.to_upper()
	var stem: String = upper.get_slice(".", 0)
	for reserved: String in ["CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"]:
		if stem == reserved:
			out = "_" + out
			break
	# Служебные имена, которые не должны быть пользовательскими сохранениями.
	if out == "index" or out.begins_with("index."):
		out = "_" + out
	return out


# ---------------------------------------------------------------- Пути/каталоги

static func _ensure_dir(path: String) -> bool:
	if path == "":
		return false
	if DirAccess.dir_exists_absolute(path):
		return true
	var err: int = DirAccess.make_dir_recursive_absolute(path)
	return err == OK or DirAccess.dir_exists_absolute(path)


static func _now() -> int:
	return int(Time.get_unix_time_from_system())


static func _time_text(unix: int) -> String:
	if unix <= 0:
		return ""
	var s: String = Time.get_datetime_string_from_unix_time(unix, true)
	return s.replace("T", " ")


static func _game_version() -> String:
	return String(ProjectSettings.get_setting("application/config/version", "1.0.0"))


static func _file_size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return 0
	return int(FileAccess.get_file_as_bytes(path).size())


# ---------------------------------------------------------------- Запись/чтение payload

## Чтение и разбор .sav; {} при ошибке (причина — _last_read_error).
static func _read_payload(path: String) -> Dictionary:
	_last_read_error = ""
	if not FileAccess.file_exists(path):
		_last_read_error = "not_found"
		return {}
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		_last_read_error = "corrupt_save"
		return {}
	var raw: Variant = bytes_to_var(bytes)
	if not (raw is Dictionary):
		_last_read_error = "corrupt_save"
		return {}
	var payload: Dictionary = raw as Dictionary
	if String(payload.get("format", "")) != FORMAT:
		_last_read_error = "corrupt_save"
		return {}
	if int(payload.get("format_version", 0)) > FORMAT_VERSION:
		_last_read_error = "unsupported_version"
		return {}
	return payload


static func _atomic_write(path: String, bytes: PackedByteArray) -> bool:
	var dir_path: String = path.get_base_dir()
	if not _ensure_dir(dir_path):
		return false
	var tmp: String = path + ".tmp"
	var old_bak: String = path + ".old"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.flush()
	f.close()
	if FileAccess.get_file_as_bytes(tmp).size() != bytes.size():
		DirAccess.remove_absolute(tmp)
		return false
	var had_old: bool = FileAccess.file_exists(path)
	if had_old:
		DirAccess.copy_absolute(path, old_bak)
	var err: int = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		# Windows может не переименовывать поверх существующего файла.
		if had_old:
			DirAccess.remove_absolute(path)
		err = DirAccess.rename_absolute(tmp, path)
	if err != OK:
		if had_old and FileAccess.file_exists(old_bak):
			DirAccess.rename_absolute(old_bak, path)
		if FileAccess.file_exists(tmp):
			DirAccess.remove_absolute(tmp)
		return false
	if had_old and FileAccess.file_exists(old_bak):
		DirAccess.remove_absolute(old_bak)
	return true


# ---------------------------------------------------------------- Метаданные

static func _build_meta(save_name: String, session: GameSession, meta: Dictionary, existing_meta: Dictionary, now: int) -> Dictionary:
	var world: WorldState = session.world
	var planet: Planet = world.planet
	var sector_count: int = planet.sectors.size() if planet != null else 0
	var map_size: String = "%d секторов" % sector_count
	var colonist_count: int = world.units.size()
	var tick_rate: float = 1.0
	if session.data != null:
		tick_rate = maxf(float(session.data.tick_rate()), 1.0)
	var created_at: int = int(existing_meta.get("created_at", 0))
	if created_at <= 0:
		created_at = int(meta.get("created_at", 0))
	if created_at <= 0:
		created_at = int(session.save_meta.get("created_at", 0))
	if created_at <= 0:
		created_at = now
	var out: Dictionary = existing_meta.duplicate(true)
	for k: Variant in meta.keys():
		out[k] = meta[k]
	var gen_settings: Variant = null
	if session.gen_settings != null:
		gen_settings = session.gen_settings.to_dict()
	elif out.get("gen_settings") is Dictionary:
		gen_settings = out.get("gen_settings")
	var start_setup: Dictionary = session.start_setup.duplicate(true) if not session.start_setup.is_empty() else (out.get("start_setup", {}) as Dictionary).duplicate(true)
	out["name"] = save_name
	out["save_name"] = save_name
	out["seed"] = planet.seed_value if planet != null else 0
	out["tick"] = world.tick
	out["colonists"] = colonist_count
	out["colonists_count"] = colonist_count
	out["sector_count"] = sector_count
	out["map_size"] = map_size
	out["map_columns"] = planet.columns if planet != null else 0
	out["map_rows"] = planet.rows if planet != null else 0
	out["saved_at"] = now
	out["saved_at_text"] = _time_text(now)
	out["date"] = out["saved_at_text"]
	out["created_at"] = created_at
	out["version"] = FORMAT_VERSION
	out["game_version"] = _game_version()
	out["playtime_seconds"] = float(world.tick) / tick_rate
	out["gen_settings"] = gen_settings
	out["start_setup"] = start_setup
	out["slots"] = session.slots.duplicate(true)
	out["state_hash"] = world.state_hash()
	return out


static func _entry_from_meta(meta: Dictionary, exists: bool = true, size: int = 0) -> Dictionary:
	var name: String = String(meta.get("save_name", meta.get("name", "")))
	return {
		"name": name,
		"save_name": name,
		"seed": int(meta.get("seed", 0)),
		"tick": int(meta.get("tick", 0)),
		"saved_at": int(meta.get("saved_at", 0)),
		"saved_at_text": String(meta.get("saved_at_text", "")),
		"date": String(meta.get("saved_at_text", "")),
		"created_at": int(meta.get("created_at", 0)),
		"colonists": int(meta.get("colonists", 0)),
		"sector_count": int(meta.get("sector_count", 0)),
		"map_size": String(meta.get("map_size", "")),
		"version": int(meta.get("version", FORMAT_VERSION)),
		"game_version": String(meta.get("game_version", "")),
		"playtime_seconds": float(meta.get("playtime_seconds", 0.0)),
		"exists": exists,
		"size": size,
		"meta": meta.duplicate(true),
	}


# ---------------------------------------------------------------- Публичный API

static func save_exists(save_name: String) -> bool:
	var path: String = get_save_path(save_name)
	return path != "" and FileAccess.file_exists(path)


static func read_save_meta(save_name: String) -> Dictionary:
	var path: String = get_save_path(save_name)
	if path == "" or not FileAccess.file_exists(path):
		return {}
	var payload: Dictionary = _read_payload(path)
	if payload.is_empty():
		return {}
	return (payload.get("meta", {}) as Dictionary).duplicate(true)


## Сохранить полное состояние партии. meta дополняется вычисленными полями
## (seed/tick/colonists/map_size/save_name/saved_at/version/state_hash/...).
static func save_game(save_name: String, session: GameSession, meta: Dictionary = {}) -> Dictionary:
	last_error = ""
	var name: String = sanitize_name(save_name)
	if name == "":
		last_error = "invalid_name"
		return {"ok": false, "reason": "invalid_name", "name": ""}
	if session == null or session.world == null or session.world.planet == null:
		last_error = "invalid_session"
		return {"ok": false, "reason": "invalid_session", "name": name}
	var dir_path: String = get_saves_dir()
	if not _ensure_dir(dir_path):
		last_error = "io_error"
		return {"ok": false, "reason": "io_error", "name": name}
	var path: String = dir_path.path_join(name + SAVE_EXT)
	var existing_meta: Dictionary = {}
	if FileAccess.file_exists(path):
		var old_payload: Dictionary = _read_payload(path)
		if not old_payload.is_empty():
			existing_meta = old_payload.get("meta", {}) as Dictionary
	var now: int = _now()
	# Перезапись того же имени в ту же секунду должна быть строго новее (для синхронизации).
	var prev_saved_at: int = int(existing_meta.get("saved_at", 0))
	if now <= prev_saved_at:
		now = prev_saved_at + 1
	var full_meta: Dictionary = _build_meta(name, session, meta if meta != null else {}, existing_meta, now)
	var payload: Dictionary = {
		"format": FORMAT,
		"format_version": FORMAT_VERSION,
		"save_name": name,
		"saved_at": now,
		"saved_at_text": full_meta.get("saved_at_text", ""),
		"meta": full_meta,
		"world": WorldSerializer.to_dict(session.world),
		"sim_state": session.sim_state_to_dict() if session.has_method("sim_state_to_dict") else {},
	}
	var bytes: PackedByteArray = var_to_bytes(payload)
	if not _atomic_write(path, bytes):
		last_error = "write_failed"
		return {"ok": false, "reason": "write_failed", "name": name}
	last_error = ""
	rebuild_index()
	return {"ok": true, "reason": "", "name": name, "path": path, "meta": full_meta, "saved_at": now, "size": bytes.size()}


## Загрузить партию. Возвращает GameSession или null; причина — SaveSystem.last_error.
static func load_game(save_name: String, data: GameData = null) -> GameSession:
	last_error = ""
	var name: String = sanitize_name(save_name)
	if name == "":
		last_error = "invalid_name"
		return null
	var path: String = get_save_path(name)
	if not FileAccess.file_exists(path):
		last_error = "not_found"
		return null
	var payload: Dictionary = _read_payload(path)
	if payload.is_empty():
		last_error = _last_read_error if _last_read_error != "" else "corrupt_save"
		return null
	var world_dict: Variant = payload.get("world", null)
	if not (world_dict is Dictionary) or (world_dict as Dictionary).is_empty():
		last_error = "corrupt_save"
		return null
	var world: WorldState = WorldSerializer.from_dict(world_dict as Dictionary)
	if world == null or world.planet == null:
		last_error = "corrupt_save"
		return null
	var meta: Dictionary = payload.get("meta", {}) as Dictionary
	# Проверка целостности: state_hash сохранён в мете при записи.
	if meta.has("state_hash"):
		var expected: int = int(meta.get("state_hash", 0))
		var actual: int = world.state_hash()
		if expected != actual:
			last_error = "checksum_mismatch"
			return null
	var d: GameData = data if data != null else GameData.get_instance()
	var session: GameSession = GameSession.from_world(world, d, meta, payload.get("sim_state", {}) as Dictionary)
	if session == null:
		last_error = "corrupt_save"
		return null
	session.save_name = name
	session.save_meta = meta.duplicate(true)
	last_error = ""
	return session


static func delete_save(save_name: String) -> bool:
	last_error = ""
	var name: String = sanitize_name(save_name)
	if name == "":
		last_error = "invalid_name"
		return false
	var path: String = get_save_path(name)
	if not FileAccess.file_exists(path):
		last_error = "not_found"
		return false
	var err: int = DirAccess.remove_absolute(path)
	if err != OK:
		last_error = "delete_failed"
		return false
	rebuild_index()
	return true


static func quick_save(session: GameSession, meta: Dictionary = {}) -> Dictionary:
	return save_game("quick", session, meta)


static func autosave(session: GameSession, meta: Dictionary = {}) -> Dictionary:
	return save_game("autosave", session, meta)


# ---------------------------------------------------------------- Список / индекс

## Сканирование папки (без записи индекса): name -> {path, saved_at, bytes, meta, entry}.
static func scan_dir(dir_path: String) -> Dictionary:
	var out: Dictionary = {}
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(SAVE_EXT):
			var path: String = dir_path.path_join(fname)
			var payload: Dictionary = _read_payload(path)
			if not payload.is_empty():
				var meta: Dictionary = payload.get("meta", {}) as Dictionary
				var sname: String = String(meta.get("save_name", payload.get("save_name", fname.trim_suffix(SAVE_EXT))))
				var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
				out[sname] = {
					"path": path, "saved_at": int(meta.get("saved_at", 0)),
					"bytes": bytes, "meta": meta,
					"entry": _entry_from_meta(meta, true, bytes.size()),
				}
		fname = dir.get_next()
	dir.list_dir_end()
	return out


## Список сохранений в произвольной папке (для синхронизации/тестов), новые первыми.
static func list_saves_in(dir_path: String) -> Array[Dictionary]:
	var raw: Dictionary = scan_dir(dir_path)
	var out: Array[Dictionary] = []
	for k: Variant in raw.keys():
		out.append((raw[k] as Dictionary)["entry"] as Dictionary)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("saved_at", 0)) != int(b.get("saved_at", 0)):
			return int(a.get("saved_at", 0)) > int(b.get("saved_at", 0))
		return String(a.get("name", "")) < String(b.get("name", ""))
	)
	return out


## Список сохранений игрока (user://saves), новые первыми; обновляет index.json.
static func list_saves() -> Array[Dictionary]:
	var dir_path: String = get_saves_dir()
	if not _ensure_dir(dir_path):
		return []
	var out: Array[Dictionary] = list_saves_in(dir_path)
	_write_index(dir_path, out)
	return out


static func _write_index(dir_path: String, entries: Array[Dictionary]) -> void:
	# Индекс — вспомогательный JSON-кэш без вложенного meta (в meta могут быть Vector2i).
	var safe: Array = []
	for e: Dictionary in entries:
		safe.append({
			"name": e.get("name", ""), "save_name": e.get("save_name", ""),
			"seed": e.get("seed", 0), "tick": e.get("tick", 0),
			"saved_at": e.get("saved_at", 0), "saved_at_text": e.get("saved_at_text", ""),
			"created_at": e.get("created_at", 0), "colonists": e.get("colonists", 0),
			"sector_count": e.get("sector_count", 0), "map_size": e.get("map_size", ""),
			"version": e.get("version", FORMAT_VERSION), "game_version": e.get("game_version", ""),
			"playtime_seconds": e.get("playtime_seconds", 0.0), "size": e.get("size", 0),
		})
	var f: FileAccess = FileAccess.open(dir_path.path_join(INDEX_FILE), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"format": FORMAT, "version": FORMAT_VERSION, "saves": safe}, "\t"))
	f.close()


## Перестроить index.json по фактическим .sav (после save/delete/sync).
static func rebuild_index(dir_path: String = "") -> Array[Dictionary]:
	var d: String = dir_path if dir_path != "" else get_saves_dir()
	if not _ensure_dir(d):
		return []
	var entries: Array[Dictionary] = list_saves_in(d)
	_write_index(d, entries)
	return entries
