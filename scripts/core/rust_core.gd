class_name RustCore
extends RefCounted
## Мост между GDScript и нативным ядром Planet Colony (Rust + GDExtension).
##
## Если собрана библиотека `addons/planet_core/bin/*.dll` и зарегистрирован
## класс `PlanetNative`, все методы уходят в Rust (backend() == "rust").
## Если библиотеки нет/она не загрузилась — используется GDScript-эталон:
## DetRng, HexGrid, BuildingFootprint и та же формула боя, что в CombatSystem
## (backend() == "gdscript"). Игра и тесты работают в обоих режимах.
##
## Отключить натив принудительно (для проверки fallback): переменная окружения
## PLANET_CORE_DISABLE_RUST=1. Потребовать натив в тестах:
## PLANET_CORE_REQUIRE_RUST=1.
##
## Формула боя в Rust использует скомпилированные константы из data/combat.json
## v1.1.0 (dice_sides/miss_face/crit_face/crit_multiplier/damage_dice/hit_dc/
## armor_absorb/min_damage). combat_config() возвращает их для сверки с JSON.

const EXTENSION_PATH: String = "res://addons/planet_core/planet_core.gdextension"
const NATIVE_CLASS: String = "PlanetNative"
const LIB_DEBUG: String = "res://addons/planet_core/bin/planet_core.windows.debug.x86_64.dll"
const LIB_RELEASE: String = "res://addons/planet_core/bin/planet_core.windows.release.x86_64.dll"
const COMBAT_JSON: String = "res://data/combat.json"
const DISABLE_ENV: String = "PLANET_CORE_DISABLE_RUST"
const COMBAT_KEYS: Array[String] = [
	"dice_sides", "miss_face", "crit_face", "crit_multiplier",
	"damage_dice", "hit_dc", "armor_absorb", "min_damage",
]

static var _native: Object = null
static var _checked: bool = false
static var _backend_note: String = ""
static var _combat_cfg: Dictionary = {}


# ------------------------------------------------------------------ backend

## Загружен ли Rust-класс. Первый вызов может загрузить GDExtension вручную,
## если проект запущен без импорта (.godot/extension_list.cfg ещё нет).
static func rust_available() -> bool:
	return _get_native() != null


## "rust" или "gdscript".
static func backend() -> String:
	return "rust" if _get_native() != null else "gdscript"


## Версия нативного ядра либо строка GDScript-fallback.
static func version() -> String:
	var n: Object = _get_native()
	if n != null:
		return str(n.version())
	return "planet_core gdscript-fallback (DetRng/HexGrid/CombatSystem reference)"


## Встроенный self-test ядра (golden vectors RNG/hex/dice) или проверка fallback.
static func health() -> bool:
	var n: Object = _get_native()
	if n != null:
		return bool(n.health())
	return _gd_health()


## Пояснение, почему выбран текущий backend (для логов/диагностики).
static func backend_note() -> String:
	_get_native()
	return _backend_note


## Экземпляр PlanetNative (для диагностики и прямых тестов); null в fallback.
static func native_instance() -> Object:
	return _get_native()


## Сбросить кэш выбора backend (нужно тестам при смене env-переменной).
static func reset_backend_cache() -> void:
	_native = null
	_checked = false
	_backend_note = ""


static func _rust_disabled() -> bool:
	var v: String = OS.get_environment(DISABLE_ENV).strip_edges().to_lower()
	return v == "1" or v == "true" or v == "yes" or v == "on"


static func _library_present() -> bool:
	return FileAccess.file_exists(LIB_DEBUG) or FileAccess.file_exists(LIB_RELEASE)


static func _get_native() -> Object:
	if _checked:
		return _native
	_checked = true
	_native = null
	_backend_note = ""
	if _rust_disabled():
		_backend_note = "disabled by %s" % DISABLE_ENV
		return null
	if ClassDB.class_exists(NATIVE_CLASS):
		_native = _instantiate_native()
		if _native != null:
			_backend_note = "native class already registered"
			return _native
	if not _library_present():
		_backend_note = "native library not built"
		return null
	# Проект мог быть запущен без импорта: подгружаем расширение явно.
	if not GDExtensionManager.is_extension_loaded(EXTENSION_PATH):
		var status: int = GDExtensionManager.load_extension(EXTENSION_PATH)
		if status != GDExtensionManager.LOAD_STATUS_OK and status != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
			_backend_note = "GDExtensionManager.load_extension failed: %d" % status
			return null
	if ClassDB.class_exists(NATIVE_CLASS):
		_native = _instantiate_native()
		if _native != null:
			_backend_note = "loaded via GDExtensionManager"
			return _native
		_backend_note = "ClassDB.instantiate(%s) failed" % NATIVE_CLASS
	else:
		_backend_note = "class %s not registered" % NATIVE_CLASS
	return null


static func _instantiate_native() -> Object:
	var obj: Variant = ClassDB.instantiate(NATIVE_CLASS)
	if obj is Object:
		return obj as Object
	return null


static func _to_vec2i_array(src: Variant) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if src is Array:
		for v: Variant in (src as Array):
			out.append(v as Vector2i)
	return out


# ------------------------------------------------------------------ RNG API

## Начальное состояние DetRng.new(seed) (для тестов/диагностики).
static func rng_seed_state(seed: int) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.rng_seed_state(seed))
	return _gd_rng_seed_state(seed)


## Первое next_u32() у DetRng.new(seed).
static func rng_next(seed: int) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.rng_next(seed))
	return _gd_rng_next(seed)


## count последовательных next_u32() у DetRng.new(seed).
static func rng_sequence(seed: int, count: int) -> Array[int]:
	var n: Object = _get_native()
	if n != null:
		var out: Array[int] = []
		for v: int in n.rng_sequence(seed, count):
			out.append(v)
		return out
	return _gd_rng_sequence(seed, count)


## Первое randf() у DetRng.new(seed).
static func rng_randf(seed: int) -> float:
	var n: Object = _get_native()
	if n != null:
		return float(n.rng_randf(seed))
	return _gd_rng_randf(seed)


## DetRng.new(seed).randi_range(from, to).
static func rng_range(seed: int, from: int, to: int) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.rng_range(seed, from, to))
	return _gd_rng_range(seed, from, to)


## DetRng.new(seed).chance(probability).
static func rng_chance(seed: int, probability: float) -> bool:
	var n: Object = _get_native()
	if n != null:
		return bool(n.rng_chance(seed, probability))
	return _gd_rng_chance(seed, probability)


## DetRng.new(seed).pick_weighted(weights) (веса: Array чисел).
static func rng_pick_weighted(seed: int, weights: Array) -> int:
	var n: Object = _get_native()
	if n != null:
		var packed: PackedFloat64Array = PackedFloat64Array()
		for w: Variant in weights:
			packed.append(float(w))
		return int(n.rng_pick_weighted(seed, packed))
	return _gd_rng_pick_weighted(seed, weights)


## Состояние после DetRng.new(seed).fork(salt).
static func rng_fork_state(seed: int, salt: int) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.rng_fork_state(seed, salt))
	return _gd_rng_fork_state(seed, salt)


# ------------------------------------------------------------------ HEX API

static func hex_distance(a: Vector2i, b: Vector2i) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.hex_distance(a, b))
	return _gd_hex_distance(a, b)


static func hex_offset_distance(col_a: int, row_a: int, col_b: int, row_b: int) -> int:
	var n: Object = _get_native()
	if n != null:
		return int(n.hex_offset_distance(col_a, row_a, col_b, row_b))
	return _gd_hex_offset_distance(col_a, row_a, col_b, row_b)


static func hex_neighbors(hex: Vector2i) -> Array[Vector2i]:
	var n: Object = _get_native()
	if n != null:
		return _to_vec2i_array(n.hex_neighbors(hex))
	return _gd_hex_neighbors(hex)


static func offset_to_axial(col: int, row: int) -> Vector2i:
	var n: Object = _get_native()
	if n != null:
		return n.offset_to_axial(col, row) as Vector2i
	return _gd_offset_to_axial(col, row)


static func axial_to_offset(hex: Vector2i) -> Vector2i:
	var n: Object = _get_native()
	if n != null:
		return n.axial_to_offset(hex) as Vector2i
	return _gd_axial_to_offset(hex)


## Axial-оффсеты формы size (1..6, clamp), центр первым.
static func footprint_offsets(size: int) -> Array[Vector2i]:
	var n: Object = _get_native()
	if n != null:
		return _to_vec2i_array(n.footprint_offsets(size))
	return _gd_footprint_offsets(size)


## Клетки footprint в offset-координатах, центр первым.
static func footprint_cells(center: Vector2i, size: int) -> Array[Vector2i]:
	var n: Object = _get_native()
	if n != null:
		return _to_vec2i_array(n.footprint_cells(center, size))
	return _gd_footprint_cells(center, size)


# ------------------------------------------------------------------ DICE API

## Один бросок атаки: d20 hit/crit/miss, затем d6 урона при попадании.
## Возвращает {roll, hit, crit, damage_die, raw, resist, damage, dc, accuracy, armor}.
static func dice_roll(
		seed: int,
		accuracy: float = 4.0,
		damage: float = 2.0,
		evasion: float = 0.0,
		armor: float = 0.0,
		resist: float = 0.0) -> Dictionary:
	var n: Object = _get_native()
	if n != null:
		return n.dice_roll(seed, accuracy, damage, evasion, armor, resist) as Dictionary
	return _gd_dice_roll(seed, accuracy, damage, evasion, armor, resist)


## Чистый расчёт урона без бросков (CombatSystem.calc_damage).
static func dice_damage(
		damage: float,
		damage_die: int,
		crit: bool,
		armor: float = 0.0,
		resist: float = 0.0) -> float:
	var n: Object = _get_native()
	if n != null:
		return float(n.dice_damage(damage, damage_die, crit, armor, resist))
	return _gd_dice_damage(damage, damage_die, crit, armor, resist)


## Подмножество data/combat.json, используемое dice_* (для сверки дрейфа).
static func combat_config() -> Dictionary:
	var n: Object = _get_native()
	if n != null:
		return n.combat_config() as Dictionary
	var full: Dictionary = _load_combat_json()
	var out: Dictionary = {}
	for k: String in COMBAT_KEYS:
		out[k] = full.get(k, _default_combat_cfg().get(k))
	return out


# ------------------------------------------------------------------ GDScript fallback: RNG

static func _gd_rng_seed_state(seed: int) -> int:
	return DetRng.new(seed).get_state()


static func _gd_rng_next(seed: int) -> int:
	return DetRng.new(seed).next_u32()


static func _gd_rng_sequence(seed: int, count: int) -> Array[int]:
	var out: Array[int] = []
	var rng: DetRng = DetRng.new(seed)
	for i: int in range(maxi(0, count)):
		out.append(rng.next_u32())
	return out


static func _gd_rng_randf(seed: int) -> float:
	return DetRng.new(seed).randf()


static func _gd_rng_range(seed: int, from: int, to: int) -> int:
	return DetRng.new(seed).randi_range(from, to)


static func _gd_rng_chance(seed: int, probability: float) -> bool:
	return DetRng.new(seed).chance(probability)


static func _gd_rng_pick_weighted(seed: int, weights: Array) -> int:
	return DetRng.new(seed).pick_weighted(weights)


static func _gd_rng_fork_state(seed: int, salt: int) -> int:
	return DetRng.new(seed).fork(salt).get_state()


# ------------------------------------------------------------------ GDScript fallback: HEX

static func _gd_hex_distance(a: Vector2i, b: Vector2i) -> int:
	return HexGrid.distance(a, b)


static func _gd_hex_offset_distance(col_a: int, row_a: int, col_b: int, row_b: int) -> int:
	return HexGrid.distance(HexGrid.offset_to_axial(col_a, row_a), HexGrid.offset_to_axial(col_b, row_b))


static func _gd_hex_neighbors(hex: Vector2i) -> Array[Vector2i]:
	return HexGrid.neighbors(hex)


static func _gd_offset_to_axial(col: int, row: int) -> Vector2i:
	return HexGrid.offset_to_axial(col, row)


static func _gd_axial_to_offset(hex: Vector2i) -> Vector2i:
	return HexGrid.axial_to_offset(hex)


static func _gd_footprint_offsets(size: int) -> Array[Vector2i]:
	return BuildingFootprint.offsets(size)


static func _gd_footprint_cells(center: Vector2i, size: int) -> Array[Vector2i]:
	# То же, что BuildingFootprint.cells(center, size, sector) для непустого сектора:
	# центр offset -> axial, + offsets, обратно в offset.
	var out: Array[Vector2i] = []
	var c_axial: Vector2i = HexGrid.offset_to_axial(center.x, center.y)
	for off: Vector2i in BuildingFootprint.offsets(size):
		out.append(HexGrid.axial_to_offset(c_axial + off))
	return out


# ------------------------------------------------------------------ GDScript fallback: DICE

static func _default_combat_cfg() -> Dictionary:
	# Резервная копия подмножества data/combat.json v1.1.0 на случай, если файл
	# недоступен (например, вырезан из экспорта). Основной источник — JSON.
	return {
		"dice_sides": 20, "miss_face": 1, "crit_face": 20, "crit_multiplier": 2.0,
		"damage_dice": 6, "hit_dc": 10, "armor_absorb": 1.0, "min_damage": 1.0,
	}


static func _load_combat_json() -> Dictionary:
	if not _combat_cfg.is_empty():
		return _combat_cfg
	var cfg: Dictionary = _default_combat_cfg()
	if FileAccess.file_exists(COMBAT_JSON):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(COMBAT_JSON))
		if parsed is Dictionary:
			for k: Variant in (parsed as Dictionary).keys():
				cfg[k] = (parsed as Dictionary)[k]
	_combat_cfg = cfg
	return _combat_cfg


static func _gd_dice_roll(
		seed: int,
		accuracy: float,
		damage: float,
		evasion: float,
		armor: float,
		resist: float) -> Dictionary:
	var cfg: Dictionary = _load_combat_json()
	var rng: DetRng = DetRng.new(seed)
	var dice_sides: int = maxi(2, int(cfg.get("dice_sides", 20)))
	var miss_face: int = clampi(int(cfg.get("miss_face", 1)), 1, dice_sides)
	var crit_face: int = clampi(int(cfg.get("crit_face", dice_sides)), 1, dice_sides)
	var roll: int = rng.randi_range(1, dice_sides)
	var dc: float = float(cfg.get("hit_dc", 10.0)) + evasion
	var hit: bool = false
	var crit: bool = false
	if roll == crit_face:
		hit = true
		crit = true
	elif roll != miss_face and float(roll) + accuracy >= dc:
		hit = true
	var r: float = clampf(resist, 0.0, 0.99)
	var damage_die: int = 0
	var raw: float = 0.0
	var final_damage: float = 0.0
	if hit:
		damage_die = rng.randi_range(1, maxi(1, int(cfg.get("damage_dice", 6))))
		raw = _gd_calc_raw(damage, damage_die, crit)
		final_damage = _gd_dice_damage(damage, damage_die, crit, armor, resist)
	return {
		"roll": roll, "hit": hit, "crit": crit, "damage_die": damage_die,
		"raw": raw, "resist": r, "damage": final_damage,
		"dc": dc, "accuracy": accuracy, "armor": armor,
	}


static func _gd_calc_raw(damage: float, damage_die: int, crit: bool) -> float:
	var cfg: Dictionary = _load_combat_json()
	var base: float = damage + float(damage_die)
	if crit:
		base *= float(cfg.get("crit_multiplier", 2.0))
	return maxf(base, 0.0)


static func _gd_dice_damage(damage: float, damage_die: int, crit: bool, armor: float, resist: float) -> float:
	var cfg: Dictionary = _load_combat_json()
	var raw: float = _gd_calc_raw(damage, damage_die, crit)
	if raw <= 0.0:
		return 0.0
	var r: float = clampf(resist, 0.0, 0.99)
	var after_resist: float = raw * (1.0 - r)
	var armor_total: float = maxf(armor, 0.0) * float(cfg.get("armor_absorb", 1.0))
	var final_damage: float = maxf(after_resist - armor_total, float(cfg.get("min_damage", 1.0)))
	return snappedf(final_damage, 0.01)


static func _gd_health() -> bool:
	if DetRng.new(42).next_u32() != 1369506609:
		return false
	if HexGrid.distance(Vector2i(0, 0), Vector2i(1, 1)) != 2:
		return false
	if _gd_footprint_cells(Vector2i(3, 4), 3) != [Vector2i(3, 4), Vector2i(4, 4), Vector2i(3, 5)]:
		return false
	var roll: Dictionary = _gd_dice_roll(42, 4.0, 2.0, 0.0, 0.0, 0.0)
	if int(roll["roll"]) != 10 or not bool(roll["hit"]) or int(roll["damage_die"]) != 5:
		return false
	if absf(float(roll["damage"]) - 7.0) > 1e-6:
		return false
	return true
