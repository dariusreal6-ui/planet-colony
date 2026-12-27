class_name SyncService
extends RefCounted
## ЛОКАЛЬНАЯ синхронизация сохранений через общую папку (например, OneDrive/Dropbox/флешка).
## Это НЕ облако, НЕ аккаунт и НЕ сеть: файлы .sav копируются/сливаются между
## user://saves и настраиваемой папкой (по умолчанию user://saves_sync, путь в user://sync.cfg).
##
## Правила слияния по имени сохранения:
##   - файла нет на одной стороне -> копируется туда (copied);
##   - обе стороны есть и байты совпадают -> пропуск;
##   - обе стороны есть и различаются -> конфликт (conflicts): побеждает более новый
##     saved_at (при равенстве — локальная версия), проигравшая версия кладётся в
##     <папка>/backups/<имя>_<saved_at>.sav; счётчик updated.
## API (static): sync_now(local_dir="", sync_dir=""), status(), set_sync_dir(path),
## get_sync_dir(), reset_sync_dir(); last_error/last_result.

const DEFAULT_SYNC_DIR: String = "user://saves_sync"
const CONFIG_PATH: String = "user://sync.cfg"

static var last_error: String = ""
static var last_result: Dictionary = {}


static func _now() -> int:
	return int(Time.get_unix_time_from_system())


static func _ensure_dir(path: String) -> bool:
	if path == "":
		return false
	if DirAccess.dir_exists_absolute(path):
		return true
	var err: int = DirAccess.make_dir_recursive_absolute(path)
	return err == OK or DirAccess.dir_exists_absolute(path)


static func _load_cfg() -> ConfigFile:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(CONFIG_PATH)
	return cfg


static func _save_last_sync(ts: int) -> void:
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value("sync", "last_sync", ts)
	cfg.save(CONFIG_PATH)


static func get_sync_dir() -> String:
	var cfg: ConfigFile = _load_cfg()
	var p: String = String(cfg.get_value("sync", "dir", DEFAULT_SYNC_DIR)).strip_edges()
	return p if p != "" else DEFAULT_SYNC_DIR


## Задать папку синхронизации (абсолютный путь или user://...). Пустая строка — сброс на default.
static func set_sync_dir(path: String) -> bool:
	last_error = ""
	var p: String = path.strip_edges()
	if p == "":
		p = DEFAULT_SYNC_DIR
	if not _ensure_dir(p):
		last_error = "cannot_create_dir"
		return false
	var cfg: ConfigFile = _load_cfg()
	cfg.set_value("sync", "dir", p)
	if cfg.save(CONFIG_PATH) != OK:
		last_error = "config_write_failed"
		return false
	return true


static func reset_sync_dir() -> void:
	set_sync_dir("")


## Статус для UI: папки, число сохранений, время последней синхронизации.
## mode = "local_folder" (честно: это не интернет-синхронизация).
static func status() -> Dictionary:
	var local_dir: String = SaveSystem.get_saves_dir()
	var sync_dir: String = get_sync_dir()
	var cfg: ConfigFile = _load_cfg()
	var local_n: int = SaveSystem.scan_dir(local_dir).size()
	var sync_n: int = SaveSystem.scan_dir(sync_dir).size()
	return {
		"mode": "local_folder",
		"is_cloud": false,
		"local_dir": local_dir,
		"sync_dir": sync_dir,
		"default_sync_dir": DEFAULT_SYNC_DIR,
		"configured": sync_dir != DEFAULT_SYNC_DIR,
		"local_saves": local_n,
		"sync_saves": sync_n,
		"last_sync": int(cfg.get_value("sync", "last_sync", 0)),
		"last_error": last_error,
		"last_result": last_result.duplicate(true),
	}


static func _copy(src: String, dst: String) -> bool:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(src)
	if bytes.is_empty():
		return false
	var dir_path: String = dst.get_base_dir()
	if not _ensure_dir(dir_path):
		return false
	var tmp: String = dst + ".tmp"
	var f: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.flush()
	f.close()
	if FileAccess.get_file_as_bytes(tmp).size() != bytes.size():
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(dst):
		DirAccess.remove_absolute(dst)
	if DirAccess.rename_absolute(tmp, dst) != OK:
		if FileAccess.file_exists(tmp):
			DirAccess.remove_absolute(tmp)
		return false
	return true


static func _backup(src_path: String, backup_dir: String, save_name: String, saved_at: int) -> String:
	if not FileAccess.file_exists(src_path):
		return ""
	if not _ensure_dir(backup_dir):
		return ""
	var base: String = "%s_%d" % [save_name, saved_at]
	var target: String = backup_dir.path_join(base + SaveSystem.SAVE_EXT)
	var n: int = 1
	while FileAccess.file_exists(target):
		target = backup_dir.path_join("%s_%d%s" % [base, n, SaveSystem.SAVE_EXT])
		n += 1
	if not _copy(src_path, target):
		return ""
	return target


## Синхронизировать локальные сохранения с папкой синхронизации (двусторонне, новее побеждает).
## local_dir/sync_dir можно передать явно (тесты); пустые — user://saves и настроенная папка.
static func sync_now(local_dir: String = "", sync_dir: String = "") -> Dictionary:
	last_error = ""
	var ldir: String = local_dir.strip_edges() if local_dir != "" else SaveSystem.get_saves_dir()
	var sdir: String = sync_dir.strip_edges() if sync_dir != "" else get_sync_dir()
	var now: int = _now()
	var res: Dictionary = {
		"ok": true, "reason": "", "local_dir": ldir, "sync_dir": sdir,
		"copied": 0, "updated": 0, "conflicts": 0,
		"copied_to_sync": 0, "copied_to_local": 0,
		"updated_sync": 0, "updated_local": 0,
		"skipped": 0, "backed_up": [], "errors": [], "last_sync": now,
	}
	if ldir == "" or sdir == "":
		res["ok"] = false
		res["reason"] = "no_sync_dir"
		last_error = "no_sync_dir"
		last_result = res.duplicate(true)
		return res
	if not _ensure_dir(ldir) or not _ensure_dir(sdir):
		res["ok"] = false
		res["reason"] = "io_error"
		last_error = "io_error"
		last_result = res.duplicate(true)
		return res
	var local: Dictionary = SaveSystem.scan_dir(ldir)
	var remote: Dictionary = SaveSystem.scan_dir(sdir)
	var names: Array = []
	for n: Variant in local.keys():
		names.append(String(n))
	for n2: Variant in remote.keys():
		if not names.has(String(n2)):
			names.append(String(n2))
	names.sort()

	var local_backups: String = ldir.path_join("backups")
	var sync_backups: String = sdir.path_join("backups")
	var errors: Array = res["errors"] as Array
	var backed_up: Array = res["backed_up"] as Array

	for name: String in names:
		var l: Dictionary = local.get(name, {}) as Dictionary
		var r: Dictionary = remote.get(name, {}) as Dictionary
		if l.is_empty() and not r.is_empty():
			# Есть только в sync -> копируем в локальные.
			if _copy(String(r["path"]), ldir.path_join(name + SaveSystem.SAVE_EXT)):
				res["copied"] = int(res["copied"]) + 1
				res["copied_to_local"] = int(res["copied_to_local"]) + 1
			else:
				errors.append("copy_to_local:" + name)
			continue
		if not l.is_empty() and r.is_empty():
			# Есть только локально -> копируем в sync.
			if _copy(String(l["path"]), sdir.path_join(name + SaveSystem.SAVE_EXT)):
				res["copied"] = int(res["copied"]) + 1
				res["copied_to_sync"] = int(res["copied_to_sync"]) + 1
			else:
				errors.append("copy_to_sync:" + name)
			continue
		# Обе стороны существуют.
		var lb: PackedByteArray = l.get("bytes", PackedByteArray()) as PackedByteArray
		var rb: PackedByteArray = r.get("bytes", PackedByteArray()) as PackedByteArray
		if lb == rb:
			res["skipped"] = int(res["skipped"]) + 1
			continue
		res["conflicts"] = int(res["conflicts"]) + 1
		var l_at: int = int(l.get("saved_at", 0))
		var r_at: int = int(r.get("saved_at", 0))
		if l_at >= r_at:
			# Побеждает локальная (при равенстве — локальная). Бэкапим sync-версию.
			var bk: String = _backup(String(r["path"]), sync_backups, name, r_at)
			if bk != "":
				backed_up.append(bk)
			if _copy(String(l["path"]), sdir.path_join(name + SaveSystem.SAVE_EXT)):
				res["updated"] = int(res["updated"]) + 1
				res["updated_sync"] = int(res["updated_sync"]) + 1
			else:
				errors.append("update_sync:" + name)
		else:
			# Побеждает sync-версия. Бэкапим локальную.
			var bk2: String = _backup(String(l["path"]), local_backups, name, l_at)
			if bk2 != "":
				backed_up.append(bk2)
			if _copy(String(r["path"]), ldir.path_join(name + SaveSystem.SAVE_EXT)):
				res["updated"] = int(res["updated"]) + 1
				res["updated_local"] = int(res["updated_local"]) + 1
			else:
				errors.append("update_local:" + name)

	res["backed_up"] = backed_up
	res["errors"] = errors
	if not errors.is_empty():
		res["ok"] = false
		res["reason"] = "partial_errors"
		last_error = "partial_errors"
	else:
		last_error = ""
	# Обновляем index.json локальной папки (если это папка сохранений игрока — тоже).
	SaveSystem.rebuild_index(ldir)
	if ldir == SaveSystem.get_saves_dir():
		SaveSystem.rebuild_index(ldir)
	_save_last_sync(now)
	last_result = res.duplicate(true)
	return res
