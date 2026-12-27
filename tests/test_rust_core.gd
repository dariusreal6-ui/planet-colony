class_name TestRustCore
extends RefCounted
## Тесты нативного ядра Rust (GDExtension `PlanetNative`) и GDScript-fallback.
##
## Запуск в общем наборе: `godot --headless --path . --script res://tests/run_tests.gd`.
## Fallback: `PLANET_CORE_DISABLE_RUST=1 godot --headless ...` — те же проверки
## проходят через GDScript-эталон. Требовать натив: `PLANET_CORE_REQUIRE_RUST=1`.
##
## Сверяем API RustCore с независимым GDScript-эталоном: DetRng, HexGrid,
## BuildingFootprint, CombatSystem.calc_damage и формулой _roll_attack (ниже
## воспроизведена по исходнику и конфигу data/combat.json).

const RustCoreScript = preload("res://scripts/core/rust_core.gd")
const COMBAT_JSON: String = "res://data/combat.json"

const RNG_SEEDS: Array = [0, 1, 2, 7, 42, 99, 123, 12345, 123456789, 20261225, -5, 2147483647, 4294967295]
const DICE_SEEDS: Array = [0, 1, 2, 3, 4, 5, 7, 11, 14, 17, 23, 42, 62, 99, 123, 777, 2024, 12345, 54321, 20261225, -7]
const RNG_GOLDEN_42: Array = [1369506609, 1227121042, 1742610489, 3639831413, 103786203, 2892188545, 1735534600, 1813258001]
const RNG_GOLDEN_0: Array = [1359758873, 3761132862, 2075758394, 25405621, 3862129951, 4186559031, 3122997712, 4244368831]


static func run_all() -> bool:
	var t: MiniTest = MiniTest.new("RustCore")
	var require_native: bool = OS.get_environment("PLANET_CORE_REQUIRE_RUST") == "1"
	var native: bool = RustCoreScript.rust_available()
	print("[RustCore] backend=%s note=%s version=%s" % [RustCoreScript.backend(), RustCoreScript.backend_note(), RustCoreScript.version()])
	if require_native:
		t.check(native, "PLANET_CORE_REQUIRE_RUST=1, но нативный backend недоступен (%s)" % RustCoreScript.backend_note())
	if native:
		t.equal(RustCoreScript.backend(), "rust", "backend() == rust при загруженном PlanetNative")
	else:
		t.equal(RustCoreScript.backend(), "gdscript", "backend() == gdscript без нативной библиотеки")
		t.check(not RustCoreScript.rust_available(), "rust_available() == false в fallback")
	_test_rng(t)
	_test_hex(t)
	_test_dice(t)
	_test_health_and_native(t, native)
	_test_gdscript_fallback_direct(t)
	return t.finish()


# ------------------------------------------------------------------ helpers

static func _combat_cfg() -> Dictionary:
	var cfg: Dictionary = {
		"dice_sides": 20, "miss_face": 1, "crit_face": 20, "crit_multiplier": 2.0,
		"damage_dice": 6, "hit_dc": 10, "armor_absorb": 1.0, "min_damage": 1.0,
	}
	if FileAccess.file_exists(COMBAT_JSON):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(COMBAT_JSON))
		if parsed is Dictionary:
			for k: Variant in (parsed as Dictionary).keys():
				cfg[k] = (parsed as Dictionary)[k]
	return cfg


static func _int_arrays_equal(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i: int in range(a.size()):
		if int(a[i]) != int(b[i]):
			return false
	return true


## Независимый эталон `CombatSystem.calc_damage` (чистая функция, без бросков).
static func _ref_calc_damage(damage: float, damage_die: int, crit: bool, armor: float, resist: float, cfg: Dictionary) -> float:
	var raw: float = maxf((damage + float(damage_die)) * (float(cfg.get("crit_multiplier", 2.0)) if crit else 1.0), 0.0)
	if raw <= 0.0:
		return 0.0
	var r: float = clampf(resist, 0.0, 0.99)
	var after_resist: float = raw * (1.0 - r)
	var armor_total: float = maxf(armor, 0.0) * float(cfg.get("armor_absorb", 1.0))
	var final_damage: float = maxf(after_resist - armor_total, float(cfg.get("min_damage", 1.0)))
	return snappedf(final_damage, 0.01)


## Независимый эталон броска: d20 hit/crit/miss + d6 + calc_damage (по _roll_attack).
static func _ref_roll(seed: int, accuracy: float, damage: float, evasion: float, armor: float, resist: float, cfg: Dictionary) -> Dictionary:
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
		raw = maxf((damage + float(damage_die)) * (float(cfg.get("crit_multiplier", 2.0)) if crit else 1.0), 0.0)
		final_damage = _ref_calc_damage(damage, damage_die, crit, armor, resist, cfg)
	return {
		"roll": roll, "hit": hit, "crit": crit, "damage_die": damage_die,
		"raw": raw, "resist": r, "damage": final_damage,
		"dc": dc, "accuracy": accuracy, "armor": armor,
	}


static func _rolls_match(actual: Dictionary, expected: Dictionary) -> bool:
	for k: String in ["roll", "hit", "crit", "damage_die"]:
		if actual.get(k) != expected.get(k):
			return false
	for k: String in ["raw", "resist", "damage", "dc", "accuracy", "armor"]:
		if absf(float(actual.get(k, 0.0)) - float(expected.get(k, 0.0))) > 0.0005:
			return false
	return true


# ------------------------------------------------------------------ RNG

static func _test_rng(t: MiniTest) -> void:
	t.check(_int_arrays_equal(RustCoreScript.rng_sequence(42, 8), RNG_GOLDEN_42), "rng_sequence(42, 8) == golden GDScript")
	t.check(_int_arrays_equal(RustCoreScript.rng_sequence(0, 8), RNG_GOLDEN_0), "rng_sequence(0, 8) == golden GDScript")
	t.equal(RustCoreScript.rng_next(42), 1369506609, "rng_next(42)")
	t.equal(RustCoreScript.rng_seed_state(42), 2654435731, "rng_seed_state(42)")
	t.equal(RustCoreScript.rng_seed_state(0), 2654435769, "rng_seed_state(0)")
	t.equal(RustCoreScript.rng_range(7, 1, 20), 3, "rng_range(7, 1, 20) == 3 (GDScript probe)")
	t.equal(RustCoreScript.rng_fork_state(123, 7), 2640053131, "rng_fork_state(123, 7) (GDScript probe)")
	t.equal(RustCoreScript.rng_pick_weighted(11, [1.0, 2.0, 3.0, 4.0]), 2, "rng_pick_weighted(11, ...) == 2")
	t.equal(RustCoreScript.rng_sequence(42, 0).size(), 0, "rng_sequence count 0 -> empty")

	for seed: int in RNG_SEEDS:
		var ref: DetRng = DetRng.new(seed)
		var ref_seq: Array = []
		for i: int in range(16):
			ref_seq.append(ref.next_u32())
		t.equal(RustCoreScript.rng_seed_state(seed), DetRng.new(seed).get_state(), "seed state seed=%d" % seed)
		t.equal(RustCoreScript.rng_next(seed), int(ref_seq[0]), "rng_next seed=%d" % seed)
		t.check(_int_arrays_equal(RustCoreScript.rng_sequence(seed, 16), ref_seq), "rng_sequence(16) seed=%d" % seed)
		t.near(RustCoreScript.rng_randf(seed), float(ref_seq[0]) / 4294967296.0, 1e-6, "rng_randf seed=%d" % seed)
		t.equal(RustCoreScript.rng_range(seed, 1, 20), DetRng.new(seed).randi_range(1, 20), "rng_range(1, 20) seed=%d" % seed)
		t.equal(RustCoreScript.rng_range(seed, -5, 5), DetRng.new(seed).randi_range(-5, 5), "rng_range(-5, 5) seed=%d" % seed)
		t.equal(RustCoreScript.rng_chance(seed, 0.25), DetRng.new(seed).chance(0.25), "rng_chance(0.25) seed=%d" % seed)
		t.equal(RustCoreScript.rng_fork_state(seed, 7), DetRng.new(seed).fork(7).get_state(), "rng_fork_state seed=%d" % seed)
		var weights: Array = [1.0, 2.0, 3.0, 4.0, 0.0]
		t.equal(RustCoreScript.rng_pick_weighted(seed, weights), DetRng.new(seed).pick_weighted(weights), "rng_pick_weighted seed=%d" % seed)

	# Семантика краевых случаев DetRng.
	t.equal(RustCoreScript.rng_range(7, 5, 5), 5, "rng_range(5, 5) == 5")
	t.equal(RustCoreScript.rng_chance(5, 0.0), false, "rng_chance(0.0) == false")
	t.equal(RustCoreScript.rng_chance(5, 1.0), true, "rng_chance(1.0) == true")
	t.equal(RustCoreScript.rng_pick_weighted(3, [0.0, 0.0]), 0, "rng_pick_weighted all-zero == 0")


# ------------------------------------------------------------------ HEX

static func _test_hex(t: MiniTest) -> void:
	# Точечные golden-значения из GDScript.
	t.equal(RustCoreScript.hex_distance(Vector2i(0, 0), Vector2i(1, 1)), 2, "hex_distance((0,0),(1,1)) == 2")
	t.equal(RustCoreScript.hex_distance(Vector2i(2, 3), Vector2i(5, -1)), 4, "hex_distance((2,3),(5,-1)) == 4")
	t.equal(RustCoreScript.hex_offset_distance(0, 0, 0, 1), 1, "hex_offset_distance((0,0),(0,1)) == 1")
	t.equal(RustCoreScript.hex_offset_distance(0, 0, 1, 1), 2, "hex_offset_distance((0,0),(1,1)) == 2 (odd-r сдвиг)")
	t.equal(RustCoreScript.offset_to_axial(3, 4), Vector2i(1, 4), "offset_to_axial(3, 4) == (1, 4)")
	t.equal(RustCoreScript.axial_to_offset(Vector2i(1, 4)), Vector2i(3, 4), "axial_to_offset((1, 4)) == (3, 4)")
	t.equal(RustCoreScript.hex_neighbors(Vector2i(2, -3)), HexGrid.neighbors(Vector2i(2, -3)), "hex_neighbors((2,-3)) == HexGrid")
	t.equal(RustCoreScript.hex_neighbors(Vector2i(0, 0)).size(), 6, "hex_neighbors size == 6")

	for size: int in range(1, 7):
		t.equal(RustCoreScript.footprint_offsets(size), BuildingFootprint.offsets(size), "footprint_offsets(%d) == BuildingFootprint.offsets" % size)
		var ref_cells: Array[Vector2i] = []
		var c_axial: Vector2i = HexGrid.offset_to_axial(3, 4)
		for off: Vector2i in BuildingFootprint.offsets(size):
			ref_cells.append(HexGrid.axial_to_offset(c_axial + off))
		t.equal(RustCoreScript.footprint_cells(Vector2i(3, 4), size), ref_cells, "footprint_cells((3,4), %d) == GDScript" % size)
	t.equal(RustCoreScript.footprint_offsets(0), BuildingFootprint.offsets(1), "footprint_offsets(0) clamped to 1")
	t.equal(RustCoreScript.footprint_offsets(99), BuildingFootprint.offsets(6), "footprint_offsets(99) clamped to 6")
	t.equal(RustCoreScript.footprint_cells(Vector2i(-2, 1), 6), BuildingFootprint.offsets(6).map(func(o: Vector2i) -> Vector2i: return HexGrid.axial_to_offset(HexGrid.offset_to_axial(-2, 1) + o)), "footprint_cells((-2,1), 6) == GDScript")

	# Массовая сверка по сетке: distance/neighbors/roundtrip/footprint.
	var mismatches: int = 0
	for row: int in range(-6, 8):
		for col: int in range(-6, 8):
			var ref_axial: Vector2i = HexGrid.offset_to_axial(col, row)
			if RustCoreScript.offset_to_axial(col, row) != ref_axial:
				mismatches += 1
			if RustCoreScript.axial_to_offset(ref_axial) != Vector2i(col, row):
				mismatches += 1
			if RustCoreScript.axial_to_offset(RustCoreScript.offset_to_axial(col, row)) != Vector2i(col, row):
				mismatches += 1
	t.equal(mismatches, 0, "offset_to_axial/axial_to_offset roundtrip по сетке 14x14")

	mismatches = 0
	var points: Array[Vector2i] = []
	for r: int in range(-4, 6):
		for q: int in range(-4, 6):
			points.append(Vector2i(q, r))
	for a: Vector2i in points:
		if RustCoreScript.hex_neighbors(a) != HexGrid.neighbors(a):
			mismatches += 1
		for b: Vector2i in points:
			var want: int = HexGrid.distance(a, b)
			if RustCoreScript.hex_distance(a, b) != want:
				mismatches += 1
			if want != RustCoreScript.hex_distance(b, a):
				mismatches += 1
			var want_off: int = HexGrid.distance(HexGrid.offset_to_axial(a.x, a.y), HexGrid.offset_to_axial(b.x, b.y))
			if RustCoreScript.hex_offset_distance(a.x, a.y, b.x, b.y) != want_off:
				mismatches += 1
	t.equal(mismatches, 0, "hex_distance/neighbors/offset_distance == GDScript на 100 точках (все пары)")

	mismatches = 0
	for row: int in range(-3, 7):
		for col: int in range(-3, 7):
			for size: int in range(0, 9):
				var ref_offsets: Array[Vector2i] = BuildingFootprint.offsets(size)
				if RustCoreScript.footprint_offsets(size) != ref_offsets:
					mismatches += 1
				var ref_fc: Array[Vector2i] = []
				var ax: Vector2i = HexGrid.offset_to_axial(col, row)
				for off: Vector2i in ref_offsets:
					ref_fc.append(HexGrid.axial_to_offset(ax + off))
				if RustCoreScript.footprint_cells(Vector2i(col, row), size) != ref_fc:
					mismatches += 1
	t.equal(mismatches, 0, "footprint_offsets/cells == GDScript на 100 центрах x размерах 0..8")
	t.check(RustCoreScript.hex_distance(Vector2i(0, 0), Vector2i(1, 0)) == 1, "соседний гекс на расстоянии 1")


# ------------------------------------------------------------------ DICE

static func _test_dice(t: MiniTest) -> void:
	var cfg: Dictionary = _combat_cfg()

	# Rust-константы должны совпадать с data/combat.json (защита от дрейфа).
	var rc: Dictionary = RustCoreScript.combat_config()
	for k: String in ["dice_sides", "miss_face", "crit_face", "crit_multiplier", "damage_dice", "hit_dc", "armor_absorb", "min_damage"]:
		t.check(rc.has(k) and absf(float(rc[k]) - float(cfg.get(k, -999.0))) <= 1e-6, "combat_config.%s == data/combat.json (%s)" % [k, str(cfg.get(k))])

	# Golden-броски (GDScript probe, accuracy 4, damage 2, evasion 0, armor 0, resist 0).
	var g: Dictionary = RustCoreScript.dice_roll(42)
	t.equal(int(g.get("roll", -1)), 10, "dice_roll(42) roll == 10")
	t.equal(bool(g.get("hit", false)), true, "dice_roll(42) hit")
	t.equal(bool(g.get("crit", true)), false, "dice_roll(42) not crit")
	t.equal(int(g.get("damage_die", -1)), 5, "dice_roll(42) damage_die == 5")
	t.near(float(g.get("raw", 0.0)), 7.0, 0.0005, "dice_roll(42) raw == 7")
	t.near(float(g.get("damage", 0.0)), 7.0, 0.0005, "dice_roll(42) damage == 7")
	var miss: Dictionary = RustCoreScript.dice_roll(7)
	t.equal(bool(miss.get("hit", true)), false, "dice_roll(7) miss")
	t.equal(int(miss.get("damage_die", -1)), 0, "miss does not roll damage die")
	t.near(float(miss.get("damage", -1.0)), 0.0, 0.0005, "miss damage == 0")

	# Эталонные комбинации статов (accuracy, damage, evasion, armor, resist).
	var combos: Array = [
		[4.0, 2.0, 0.0, 0.0, 0.0],
		[4.0, 2.0, 2.0, 0.0, 0.0],
		[4.0, 2.0, 0.0, 1.0, 0.25],
		[0.0, 5.0, 0.0, 0.0, 0.0],
		[12.0, 7.5, 1.0, 2.0, 0.5],
		[4.5, 3.0, 0.5, 1.5, 0.85],
		[-3.0, 2.0, 4.0, 0.0, 0.0],
	]
	var saw_crit: bool = false
	var saw_miss: bool = false
	var saw_hit: bool = false
	for seed: int in DICE_SEEDS:
		for combo: Array in combos:
			var expected: Dictionary = _ref_roll(seed, float(combo[0]), float(combo[1]), float(combo[2]), float(combo[3]), float(combo[4]), cfg)
			var actual: Dictionary = RustCoreScript.dice_roll(seed, float(combo[0]), float(combo[1]), float(combo[2]), float(combo[3]), float(combo[4]))
			t.check(_rolls_match(actual, expected), "dice_roll seed=%d stats=%s == GDScript reference (actual=%s expected=%s)" % [seed, str(combo), str(actual), str(expected)])
			if bool(expected["crit"]):
				saw_crit = true
			if not bool(expected["hit"]):
				saw_miss = true
			else:
				saw_hit = true
	t.check(saw_crit, "набор содержит критический удар (натуральная 20)")
	t.check(saw_miss, "набор содержит промах")
	t.check(saw_hit, "набор содержит обычное попадание")

	# Чистый расчёт урона: сетка значений против эталона calc_damage.
	var mismatches: int = 0
	for damage: float in [-3.0, 0.0, 1.0, 2.0, 3.5, 5.0, 7.0, 10.0]:
		for die: int in range(1, 7):
			for crit: bool in [false, true]:
				for armor: float in [0.0, 0.5, 1.0, 3.0]:
					for resist: float in [0.0, 0.25, 0.5, 0.85, 1.0]:
						var want: float = _ref_calc_damage(damage, die, crit, armor, resist, cfg)
						var got: float = RustCoreScript.dice_damage(damage, die, crit, armor, resist)
						if absf(got - want) > 0.0005:
							mismatches += 1
	t.equal(mismatches, 0, "dice_damage == CombatSystem.calc_damage на сетке 8x6x2x4x5")

	# Golden-пример из GDScript: calc_damage(damage=2, die=4, crit=true, armor=1, resist=0.25) == 8.0.
	t.near(RustCoreScript.dice_damage(2.0, 4, true, 1.0, 0.25), 8.0, 0.0005, "dice_damage(2,4,crit,1,0.25) == 8.0")
	t.near(RustCoreScript.dice_damage(2.0, 4, false, 10.0, 0.0), 1.0, 0.0005, "min_damage == 1.0 после брони")
	t.near(RustCoreScript.dice_damage(100.0, 0, false, 0.0, 5.0), 1.0, 0.0005, "resist клампится к 0.99, не к 0.85")
	t.near(RustCoreScript.dice_damage(-10.0, 1, false, 0.0, 0.0), 0.0, 0.0005, "raw <= 0 -> 0.0, не min_damage")


# ------------------------------------------------------------------ health / native

static func _test_health_and_native(t: MiniTest, native: bool) -> void:
	t.equal(RustCoreScript.health(), true, "RustCore.health() == true")
	t.equal(RustCoreScript.rust_available(), native, "rust_available() согласован с реальным backend")
	t.check(str(RustCoreScript.version()).begins_with("planet_core"), "version() начинается с planet_core")
	t.check(str(RustCoreScript.backend_note()).length() > 0, "backend_note() непустой")

	if not native:
		t.check(not ClassDB.class_exists("PlanetNative") or RustCoreScript._rust_disabled(), "в fallback класс либо отсутствует, либо Rust отключён env")
		t.equal(RustCoreScript.native_instance(), null, "native_instance() == null в fallback")
		return

	t.check(ClassDB.class_exists("PlanetNative"), "ClassDB.class_exists('PlanetNative')")
	var fresh: Variant = ClassDB.instantiate("PlanetNative")
	t.check(fresh is Object and fresh is RefCounted, "ClassDB.instantiate('PlanetNative') -> RefCounted Object")
	var inst: Object = RustCoreScript.native_instance()
	t.check(inst != null, "native_instance() != null")
	if inst == null:
		return
	t.equal(str(inst.backend()), "rust", "PlanetNative.backend() == rust")
	t.check(str(inst.version()).begins_with("planet_core"), "PlanetNative.version() начинается с planet_core")
	t.equal(bool(inst.health()), true, "PlanetNative.health() == true")
	# Прямые вызовы нативного класса (в обход моста).
	t.equal(int(inst.rng_next(42)), 1369506609, "PlanetNative.rng_next(42) прямой вызов")
	t.equal(int(inst.rng_seed_state(0)), 2654435769, "PlanetNative.rng_seed_state(0)")
	t.equal(int(inst.hex_distance(Vector2i(0, 0), Vector2i(1, 1))), 2, "PlanetNative.hex_distance прямой вызов")
	t.equal(inst.footprint_offsets(4).size(), 4, "PlanetNative.footprint_offsets(4).size() == 4")
	t.equal(inst.footprint_cells(Vector2i(3, 4), 6), [Vector2i(3, 4), Vector2i(4, 4), Vector2i(3, 3), Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5)], "PlanetNative.footprint_cells((3,4),6)")
	t.equal(inst.hex_neighbors(Vector2i(2, -3)), HexGrid.neighbors(Vector2i(2, -3)), "PlanetNative.hex_neighbors == HexGrid")
	var direct: Dictionary = inst.dice_roll(42, 4.0, 2.0, 0.0, 0.0, 0.0)
	t.check(_rolls_match(direct, _ref_roll(42, 4.0, 2.0, 0.0, 0.0, 0.0, _combat_cfg())), "PlanetNative.dice_roll(42) == GDScript reference")
	t.near(float(inst.dice_damage(2.0, 4, true, 1.0, 0.25)), 8.0, 0.0005, "PlanetNative.dice_damage(2,4,crit,1,0.25) == 8.0")


# ------------------------------------------------------------------ fallback coverage

## Fallback-функции проверяются напрямую ВСЕГДА, даже при активном Rust:
## так обычный прогон run_tests доказывает работоспособность GDScript-эталона.
static func _test_gdscript_fallback_direct(t: MiniTest) -> void:
	# RNG
	t.equal(RustCoreScript._gd_rng_next(42), 1369506609, "fallback rng_next(42)")
	t.check(_int_arrays_equal(RustCoreScript._gd_rng_sequence(42, 8), RNG_GOLDEN_42), "fallback rng_sequence(42, 8) == golden")
	t.equal(RustCoreScript._gd_rng_seed_state(42), 2654435731, "fallback rng_seed_state(42)")
	t.equal(RustCoreScript._gd_rng_range(7, 1, 20), 3, "fallback rng_range(7, 1, 20) == 3")
	t.equal(RustCoreScript._gd_rng_chance(5, 0.25), DetRng.new(5).chance(0.25), "fallback rng_chance == DetRng")
	t.equal(RustCoreScript._gd_rng_pick_weighted(11, [1.0, 2.0, 3.0, 4.0]), 2, "fallback rng_pick_weighted(11) == 2")
	t.equal(RustCoreScript._gd_rng_fork_state(123, 7), 2640053131, "fallback rng_fork_state(123, 7) == 2640053131")
	t.near(RustCoreScript._gd_rng_randf(99), 0.31463878508657, 1e-12, "fallback rng_randf(99)")
	# HEX
	t.equal(RustCoreScript._gd_hex_distance(Vector2i(2, 3), Vector2i(5, -1)), 4, "fallback hex_distance")
	t.equal(RustCoreScript._gd_hex_offset_distance(0, 0, 0, 1), 1, "fallback hex_offset_distance (adjacent)")
	t.equal(RustCoreScript._gd_hex_offset_distance(0, 0, 1, 1), 2, "fallback hex_offset_distance (odd-r shift)")
	t.equal(RustCoreScript._gd_hex_neighbors(Vector2i(2, -3)), HexGrid.neighbors(Vector2i(2, -3)), "fallback hex_neighbors")
	t.equal(RustCoreScript._gd_offset_to_axial(3, 4), Vector2i(1, 4), "fallback offset_to_axial")
	t.equal(RustCoreScript._gd_axial_to_offset(Vector2i(1, 4)), Vector2i(3, 4), "fallback axial_to_offset")
	t.equal(RustCoreScript._gd_footprint_offsets(5), BuildingFootprint.offsets(5), "fallback footprint_offsets(5)")
	t.equal(RustCoreScript._gd_footprint_cells(Vector2i(3, 4), 6), [Vector2i(3, 4), Vector2i(4, 4), Vector2i(3, 3), Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5)], "fallback footprint_cells((3,4), 6)")
	# DICE
	var cfg: Dictionary = _combat_cfg()
	for seed: int in [0, 1, 3, 7, 42, 12345]:
		var expected: Dictionary = _ref_roll(seed, 4.0, 2.0, 0.0, 0.0, 0.0, cfg)
		var actual: Dictionary = RustCoreScript._gd_dice_roll(seed, 4.0, 2.0, 0.0, 0.0, 0.0)
		t.check(_rolls_match(actual, expected), "fallback _gd_dice_roll seed=%d == GDScript reference" % seed)
	t.near(RustCoreScript._gd_dice_damage(2.0, 4, true, 1.0, 0.25), 8.0, 1e-9, "fallback _gd_dice_damage(2,4,crit,1,0.25) == 8.0")
	t.near(RustCoreScript._gd_dice_damage(100.0, 0, false, 0.0, 5.0), 1.0, 1e-9, "fallback _gd_dice_damage resist clamp 0.99")
	t.equal(RustCoreScript._gd_health(), true, "fallback _gd_health() == true")
