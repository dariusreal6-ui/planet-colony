extends SceneTree
## Самостоятельный smoke-тест Rust-ядра (GDExtension) в Godot headless.
##
##   godot --headless --path . --script res://tests/rust_core_smoke.gd
##   PLANET_CORE_DISABLE_RUST=1 godot --headless --path . --script res://tests/rust_core_smoke.gd
##
## По умолчанию требует нативный backend ("rust") и падает, если DLL не
## загрузилась. С PLANET_CORE_DISABLE_RUST=1 проверяет GDScript-fallback.
## Код возврата 0 — все проверки прошли, 1 — есть провал.
##
## Не заменяет tests/test_rust_core.gd (там сверка с эталоном на сотнях входов);
## это быстрый вертикальный срез: ClassDB -> PlanetNative -> вызовы -> exit 0.

const RustCoreScript = preload("res://scripts/core/rust_core.gd")

var _passed: int = 0
var _failed: int = 0
var _messages: Array[String] = []


func _initialize() -> void:
	var disabled: bool = _env_truthy("PLANET_CORE_DISABLE_RUST")
	var require_native: bool = _env_truthy("PLANET_CORE_REQUIRE_RUST") or not disabled
	var expect_native: bool = not disabled
	print("=== RustCore smoke: expect=%s ===" % ("rust" if expect_native else "gdscript-fallback"))

	_check(RustCoreScript.rust_available() == expect_native, "rust_available() == %s (note: %s)" % [str(expect_native), RustCoreScript.backend_note()])
	_check(RustCoreScript.backend() == ("rust" if expect_native else "gdscript"), "backend() == %s (actual: %s)" % ["rust" if expect_native else "gdscript", RustCoreScript.backend()])
	_check(RustCoreScript.health(), "health() == true")
	_check(str(RustCoreScript.version()).begins_with("planet_core"), "version() начинается с planet_core: %s" % RustCoreScript.version())

	if expect_native:
		_check(ClassDB.class_exists("PlanetNative"), "ClassDB.class_exists('PlanetNative')")
		var fresh: Variant = ClassDB.instantiate("PlanetNative")
		_check(fresh != null and fresh is Object, "ClassDB.instantiate('PlanetNative') != null")
		var inst: Object = RustCoreScript.native_instance()
		_check(inst != null, "RustCore.native_instance() != null")
		if inst != null:
			_check(bool(inst.health()), "PlanetNative.health() == true")
			_check(str(inst.backend()) == "rust", "PlanetNative.backend() == 'rust'")
			_check(int(inst.rng_next(42)) == 1369506609, "PlanetNative.rng_next(42) == 1369506609")
			_check(int(inst.hex_distance(Vector2i(0, 0), Vector2i(1, 1))) == 2, "PlanetNative.hex_distance((0,0),(1,1)) == 2")
	else:
		_check(not ClassDB.class_exists("PlanetNative") or RustCoreScript._rust_disabled(), "fallback: класс не зарегистрирован или Rust отключён env")
		_check(RustCoreScript.native_instance() == null, "fallback: native_instance() == null")

	# RNG: golden-векторы DetRng (GDScript probe).
	_check(RustCoreScript.rng_next(42) == 1369506609, "rng_next(42) == 1369506609")
	_check(RustCoreScript.rng_sequence(42, 8) == [1369506609, 1227121042, 1742610489, 3639831413, 103786203, 2892188545, 1735534600, 1813258001], "rng_sequence(42, 8) == golden")
	_check(RustCoreScript.rng_range(7, 1, 20) == 3, "rng_range(7, 1, 20) == 3")
	_check(RustCoreScript.rng_fork_state(123, 7) == 2640053131, "rng_fork_state(123, 7) == 2640053131")
	_check(RustCoreScript.rng_pick_weighted(11, [1.0, 2.0, 3.0, 4.0]) == 2, "rng_pick_weighted(11, [1,2,3,4]) == 2")
	_check(RustCoreScript.rng_chance(5, 0.0) == false and RustCoreScript.rng_chance(5, 1.0) == true, "rng_chance edge cases")

	# HEX.
	_check(RustCoreScript.hex_distance(Vector2i(2, 3), Vector2i(5, -1)) == 4, "hex_distance((2,3),(5,-1)) == 4")
	_check(RustCoreScript.offset_to_axial(3, 4) == Vector2i(1, 4), "offset_to_axial(3,4) == (1,4)")
	_check(RustCoreScript.axial_to_offset(Vector2i(1, 4)) == Vector2i(3, 4), "axial_to_offset(1,4) == (3,4)")
	_check(RustCoreScript.hex_neighbors(Vector2i(0, 0)).size() == 6, "hex_neighbors count == 6")
	_check(RustCoreScript.footprint_offsets(4) == [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1)], "footprint_offsets(4) == GDScript shape")
	_check(RustCoreScript.footprint_cells(Vector2i(3, 4), 6) == [Vector2i(3, 4), Vector2i(4, 4), Vector2i(3, 3), Vector2i(2, 3), Vector2i(2, 4), Vector2i(2, 5)], "footprint_cells((3,4), 6) == GDScript shape")
	_check(RustCoreScript.footprint_offsets(99).size() == 6, "footprint_offsets(99) clamped to 6")

	# DICE: golden values from GDScript probe.
	var g: Dictionary = RustCoreScript.dice_roll(42)
	_check(int(g.get("roll", -1)) == 10 and bool(g.get("hit", false)) and not bool(g.get("crit", true)), "dice_roll(42) -> roll 10, hit, no crit")
	_check(int(g.get("damage_die", -1)) == 5, "dice_roll(42) -> d6 == 5")
	_check(absf(float(g.get("raw", 0.0)) - 7.0) < 0.0005 and absf(float(g.get("damage", 0.0)) - 7.0) < 0.0005, "dice_roll(42) -> raw 7, damage 7")
	var m: Dictionary = RustCoreScript.dice_roll(7)
	_check(not bool(m.get("hit", true)) and int(m.get("damage_die", -1)) == 0 and absf(float(m.get("damage", -1.0))) < 0.0005, "dice_roll(7) -> miss, no damage die, 0 damage")
	_check(absf(RustCoreScript.dice_damage(2.0, 4, true, 1.0, 0.25) - 8.0) < 0.0005, "dice_damage(2,4,crit,1,0.25) == 8.0")
	_check(absf(RustCoreScript.dice_damage(2.0, 4, false, 10.0, 0.0) - 1.0) < 0.0005, "dice_damage min_damage == 1.0")

	# Fallback-функции напрямую (работают всегда).
	_check(RustCoreScript._gd_rng_next(42) == 1369506609, "fallback _gd_rng_next(42) == 1369506609")
	_check(RustCoreScript._gd_footprint_offsets(5) == [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0)], "fallback _gd_footprint_offsets(5)")
	_check(absf(RustCoreScript._gd_dice_damage(2.0, 4, true, 1.0, 0.25) - 8.0) < 1e-9, "fallback _gd_dice_damage == 8.0")
	_check(RustCoreScript._gd_health(), "fallback _gd_health() == true")

	var status: String = "OK" if _failed == 0 else "FAIL"
	print("=== RustCore smoke [%s]: backend=%s, passed=%d, failed=%d ===" % [status, RustCoreScript.backend(), _passed, _failed])
	for msg: String in _messages:
		print("  FAIL: " + msg)
	if _failed == 0:
		print("RUST_SMOKE_OK backend=%s" % RustCoreScript.backend())
	else:
		print("RUST_SMOKE_FAIL backend=%s" % RustCoreScript.backend())
	quit(0 if _failed == 0 else 1)


func _check(condition: bool, message: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		_messages.append(message)


func _env_truthy(name: String) -> bool:
	var v: String = OS.get_environment(name).strip_edges().to_lower()
	return v == "1" or v == "true" or v == "yes" or v == "on"
