class_name GameData
extends RefCounted
## Загрузчик игровых правил из res://data/*.json.
## Числовые балансные значения в коде не хранятся — только здесь, из JSON.

const DATA_DIR: String = "res://data"

var config: Dictionary = {}
var resources: Dictionary = {}
var terrain: Dictionary = {}
var biomes: Dictionary = {}
var tech_tree: Dictionary = {}
var colony: Dictionary = {}
var colonists: Dictionary = {}
var skills: Dictionary = {}
var buildings: Dictionary = {}
var factions: Dictionary = {}
## Этап 5: потребности, рецепты, предметы, бой.
var needs: Dictionary = {}
var recipes: Dictionary = {}
var items: Dictionary = {}
var combat: Dictionary = {}
## Этап 6: правила действий поселений на глобальной карте (грабёж, кулдаун, союз).
var settlement_actions: Dictionary = {}
## Этап 6: визуальный слой (палитра, размеры) — в симуляции не участвует.
var visual: Dictionary = {}
## Этап 6: календарь для отображения (день недели, сезоны, погода, доля света) — визуальный слой.
var calendar: Dictionary = {}
## Этап A (управление колонистами): расписание дня (блоки, шаблоны будней и выходных).
var schedule: Dictionary = {}
## Этап A: виды работ и приоритеты (0 — выключено, 1..4).
var work_priorities: Dictionary = {}
## Этап A: пул имён колонистов по полу.
var names: Dictionary = {}
## Наполнение мира: ягодные кусты, норы зайцев, параметры охоты (data/wildlife.json).
var wildlife: Dictionary = {}
## Происхождения и трейты колонистов (data/colonist_origins.json): origins/traits/free_points.
var colonist_origins: Dictionary = {}

static var _instance: GameData = null


static func get_instance() -> GameData:
	if _instance == null:
		_instance = GameData.new()
		_instance.load_all()
	return _instance


func load_all(dir: String = DATA_DIR) -> void:
	config = _read_json(dir + "/config.json")
	resources = _read_json(dir + "/resources.json")
	terrain = _read_json(dir + "/terrain.json")
	biomes = _read_json(dir + "/biomes.json")
	tech_tree = _read_json(dir + "/tech_tree.json")
	colony = _read_json(dir + "/colony.json")
	colonists = _read_json(dir + "/colonists.json")
	skills = _read_json(dir + "/skills.json")
	buildings = _read_json(dir + "/buildings.json")
	factions = _read_json(dir + "/factions.json")
	needs = _read_json(dir + "/needs.json")
	recipes = _read_json(dir + "/recipes.json")
	items = _read_json(dir + "/items.json")
	combat = _read_json(dir + "/combat.json")
	settlement_actions = _read_json(dir + "/settlement_actions.json")
	visual = _read_json(dir + "/visual.json")
	calendar = _read_json(dir + "/calendar.json")
	schedule = _read_json(dir + "/schedule.json")
	work_priorities = _read_json(dir + "/work_priorities.json")
	names = _read_json(dir + "/names.json")
	wildlife = _read_json(dir + "/wildlife.json")
	colonist_origins = _read_json(dir + "/colonist_origins.json")


## Настройки дикой природы (wildlife.json). Пустой словарь, если файла нет.
func wildlife_cfg(key: String, default_value: Variant = null) -> Variant:
	if wildlife.has(key):
		return wildlife[key]
	return default_value


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("GameData: файл не найден: " + path)
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("GameData: не удалось открыть: " + path)
		return {}
	var text: String = f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GameData: некорректный JSON: " + path)
		return {}
	return parsed as Dictionary


# ---------- Удобные геттеры с значениями по умолчанию ----------

## Значение по умолчанию для лимита тиков за кадр (config.json tick.max_ticks_per_frame).
const MAX_TICKS_PER_FRAME_DEFAULT: int = 5


func tick_rate() -> int:
	return maxi(1, int((config.get("tick", {}) as Dictionary).get("rate", 10)))


## Лимит тиков за один кадр (config.json tick.max_ticks_per_frame). Всё, что сверх
## лимита, отбрасывается: после сворачивания окна мир не «догоняет» рывком.
func max_ticks_per_frame() -> int:
	return maxi(1, int((config.get("tick", {}) as Dictionary).get("max_ticks_per_frame", MAX_TICKS_PER_FRAME_DEFAULT)))


func sector_count() -> int:
	return maxi(1, int((config.get("planet", {}) as Dictionary).get("sector_count", 6)))


func default_seed() -> int:
	return int(config.get("seed", 1))


func sector_width() -> int:
	return maxi(4, int((config.get("sector", {}) as Dictionary).get("width", 16)))


func sector_height() -> int:
	return maxi(4, int((config.get("sector", {}) as Dictionary).get("height", 16)))


func terrain_entry(terrain_id: String) -> Dictionary:
	return terrain.get(terrain_id, {}) as Dictionary


func resource_entry(res_id: String) -> Dictionary:
	return resources.get(res_id, {}) as Dictionary


func biome_entry(biome_id: String) -> Dictionary:
	return biomes.get(biome_id, {}) as Dictionary


func resource_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in resources.keys():
		out.append(String(key))
	return out


func biome_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in biomes.keys():
		out.append(String(key))
	return out


## Множитель добычи/плотности ресурса в биоме (по умолчанию 1.0).
func biome_resource_multiplier(biome_id: String, res_id: String) -> float:
	var b: Dictionary = biome_entry(biome_id)
	var mults: Dictionary = b.get("resource_multiplier", {}) as Dictionary
	return float(mults.get(res_id, 1.0))


# ---------- Этап 2: колонии, колонисты, навыки, постройки ----------

func colony_stages() -> Array:
	return colony.get("stages", []) as Array


func colony_cfg(key: String, default_value: Variant = 0.0) -> Variant:
	return colony.get(key, default_value)


func colonist_entry(type_id: String) -> Dictionary:
	return colonists.get(type_id, {}) as Dictionary


func colonist_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in colonists.keys():
		out.append(String(key))
	return out


func skill_entry(skill_id: String) -> Dictionary:
	return skills.get(skill_id, {}) as Dictionary


func skill_rate_per_level(skill_id: String) -> float:
	return float(skill_entry(skill_id).get("rate_per_level", 0.5))


## Опыт до следующего уровня: xp_base * xp_growth^level (согласованное решение:
## «опыт до уровня L = 100 * 1.6^(L-1)», т.е. для текущего уровня level -> level+1).
## Поля xp_base / xp_growth — из data/skills.json, числа в коде не хранятся.
func skill_xp_to_next(skill_id: String, level: int) -> float:
	var entry: Dictionary = skill_entry(skill_id)
	var base: float = float(entry.get("xp_base", 100.0))
	var growth: float = float(entry.get("xp_growth", 1.6))
	return maxf(base * pow(growth, float(maxi(level, 0))), 0.001)


## То же без привязки к навыку (для отладки/тестов): порог с level = 0.
func skill_xp_threshold(skill_id: String, level: int) -> float:
	return skill_xp_to_next(skill_id, level)


func skill_max_level(skill_id: String) -> int:
	return maxi(1, int(skill_entry(skill_id).get("max_level", 5)))


func building_entry(type_id: String) -> Dictionary:
	return buildings.get(type_id, {}) as Dictionary


func building_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in buildings.keys():
		out.append(String(key))
	return out


func building_provides(type_id: String) -> Dictionary:
	return building_entry(type_id).get("provides", {}) as Dictionary


## Стартовые настройки из config.json: сколько колонистов и ресурсов на старте.
func start_cfg() -> Dictionary:
	return config.get("start", {}) as Dictionary


# ---------- Этап 2+: фракции ----------

func faction_entry(faction_id: String) -> Dictionary:
	return _faction_map().get(faction_id, {}) as Dictionary


func faction_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in _faction_map().keys():
		out.append(String(key))
	out.sort()
	return out


func faction_title(faction_id: String) -> String:
	return String(faction_entry(faction_id).get("title", faction_id))


func faction_color(faction_id: String) -> Color:
	return Color(String(faction_entry(faction_id).get("color", "#ffffff")))


## Активны ли бонусы фракций в экономике (пока выключены — "потом").
func faction_bonuses_active() -> bool:
	return bool(factions.get("bonuses_active", false))


func _faction_map() -> Dictionary:
	return factions.get("factions", {}) as Dictionary


# ---------- Этап 5: время, задержка ввода, интервал хеша ----------

## Тиков в игровых сутках (config.json ticks_per_day, по умолчанию 600).
func ticks_per_day() -> int:
	return maxi(1, int(config.get("ticks_per_day", 600)))


## Задержка ввода в тиках: execute_tick = issued_tick + input_delay (по умолчанию 2).
func input_delay() -> int:
	return maxi(0, int(config.get("input_delay", 2)))


## Интервал хеша состояния в тиках (по умолчанию 10).
func hash_interval() -> int:
	return maxi(1, int(config.get("hash_interval", 10)))


## Этап 3: сколько тиков юнит ждёт занятую клетку, прежде чем искать обход
## (config.json -> pathfinding.blocked_ticks, по умолчанию 3).
func blocked_ticks() -> int:
	return maxi(1, int((config.get("pathfinding", {}) as Dictionary).get("blocked_ticks", 3)))


func max_units_per_cell() -> int:
	return maxi(1, int((config.get("pathfinding", {}) as Dictionary).get("max_units_per_cell", 10)))


## v16: лимит юнитов ОДНОГО владельца в одном секторе (200). Считаются все юниты
## владельца в секторе (колонисты, воины, резерв); у других владельцев свои 200.
func max_units_per_sector() -> int:
	return maxi(1, int((config.get("pathfinding", {}) as Dictionary).get("max_units_per_sector", 200)))


# ---------- Этап 5: потребности, рецепты, предметы, бой ----------

## Секция needs.json ("satiety", "eat", "work", "health", "growth", "teaching", "odd_jobs").
func needs_cfg(section: String) -> Dictionary:
	return needs.get(section, {}) as Dictionary


func recipe_entry(recipe_id: String) -> Dictionary:
	return recipes.get(recipe_id, {}) as Dictionary


func recipe_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in recipes.keys():
		out.append(String(key))
	out.sort()
	return out


## Рецепты, привязанные к зданию type_id.
func recipes_for_building(type_id: String) -> Array[String]:
	var out: Array[String] = []
	for rid: String in recipe_ids():
		if String(recipe_entry(rid).get("building", "")) == type_id:
			out.append(rid)
	return out


func item_entry(item_id: String) -> Dictionary:
	return items.get(item_id, {}) as Dictionary


func item_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in items.keys():
		out.append(String(key))
	out.sort()
	return out


## Правила действий на глобальной карте (data/settlement_actions.json).
func settlement_actions_cfg() -> Dictionary:
	return settlement_actions


func settlement_cfg(key: String) -> Dictionary:
	var v: Variant = settlement_actions.get(key, {})
	if v is Dictionary:
		return v as Dictionary
	return {}


## Календарь (data/calendar.json) — только для отрисовки верхней панели и света/ночи.
func calendar_cfg() -> Dictionary:
	return calendar


## v18: час старта партии (calendar.json start_hour, по умолчанию 0 — совместимость).
func calendar_start_hour() -> int:
	return clampi(int(calendar.get("start_hour", 0)), 0, 23)


## v18: сдвиг тиков от полуночи до старта (start_hour * ticks_per_day / 24).
func calendar_offset_ticks() -> int:
	return (calendar_start_hour() * ticks_per_day()) / 24


## v18: номер суток с учётом старта утром (сутки перекатываются в полночь).
## tick 0 при start_hour=8 — это 08:00 дня 0; day_index растёт в 00:00.
func calendar_day_index(tick: int) -> int:
	var tpd: int = maxi(1, ticks_per_day())
	return int((tick + calendar_offset_ticks()) / tpd)


## Дней в неделе (calendar.json days_per_week, по умолчанию 7).
func days_per_week() -> int:
	return maxi(1, int(calendar.get("days_per_week", 7)))


# ---------- Этап A: расписание, приоритеты работ, имена колонистов ----------

## Расписание дня (data/schedule.json): blocks, block_order, day_kinds, min_sleep_hours_per_day.
func schedule_cfg() -> Dictionary:
	return schedule


## Список идентификаторов блоков расписания в порядке block_order (sleep, work, rest, free).
func schedule_block_ids() -> Array[String]:
	var out: Array[String] = []
	var order: Variant = schedule.get("block_order", [])
	if order is Array:
		for b: Variant in (order as Array):
			out.append(String(b))
	if out.is_empty():
		var keys: Array = (schedule.get("blocks", {}) as Dictionary).keys()
		keys.sort()
		for k: Variant in keys:
			out.append(String(k))
	return out


## Запись блока расписания ({} — нет такого блока).
func schedule_block(block_id: String) -> Dictionary:
	return (schedule.get("blocks", {}) as Dictionary).get(block_id, {}) as Dictionary


## Есть ли такой блок в data/schedule.json.
func has_schedule_block(block_id: String) -> bool:
	return not schedule_block(block_id).is_empty()


## Заглавие блока (для подписей UI). Если данных нет — пустая строка (UI покажет «недоступно»).
func schedule_block_title(block_id: String) -> String:
	var e: Dictionary = schedule_block(block_id)
	if e.is_empty():
		return ""
	return String(e.get("title", block_id))


## Минимальное число часов сна в сутках (schedule.min_sleep_hours_per_day).
func min_sleep_hours_per_day() -> int:
	return maxi(0, int(schedule.get("min_sleep_hours_per_day", 0)))


## Количество часов в сутках для сетки расписания (schedule.hours_per_day, по умолчанию 24).
func schedule_hours_per_day() -> int:
	return maxi(1, int(schedule.get("hours_per_day", 24)))


## v17: усталость (schedule.fatigue): скорость накопления/восстановления за игровой час
## и сила штрафов. Значения по умолчанию — если ключа нет в data/schedule.json.
func fatigue_cfg(key: String, default_value: float) -> float:
	var f: Dictionary = schedule.get("fatigue", {}) as Dictionary
	return float(f.get(key, default_value))


## v17: радиусы обзора (config.visibility): unit_radius / colony_radius / building_radius.
func visibility_cfg(key: String, default_value: int = 4) -> int:
	var v: Dictionary = config.get("visibility", {}) as Dictionary
	return maxi(0, int(v.get(key, default_value)))


## v17: сколько игровых часов проходит за dt секунд (ticks_per_day * tick_dt = сутки).
func game_hours_per_second() -> float:
	var day_seconds: float = float(ticks_per_day()) / float(maxi(1, tick_rate()))
	return 24.0 / maxf(day_seconds, 0.001)


## Виды дня в порядке day_kind_order: ["weekday", "weekend"].
func day_kind_ids() -> Array[String]:
	var out: Array[String] = []
	var order: Variant = schedule.get("day_kind_order", [])
	if order is Array:
		for k: Variant in (order as Array):
			out.append(String(k))
	if out.is_empty():
		var keys: Array = (schedule.get("day_kinds", {}) as Dictionary).keys()
		keys.sort()
		for k2: Variant in keys:
			out.append(String(k2))
	return out


## Запись вида дня: {"title": ..., "template": [блок по часам]} ({} — нет такого).
func day_kind_entry(day_kind: String) -> Dictionary:
	return (schedule.get("day_kinds", {}) as Dictionary).get(day_kind, {}) as Dictionary


## Шаблон расписания вида дня (массив блоков по часам суток, пусто — нет данных).
func day_kind_template(day_kind: String) -> Array[String]:
	var out: Array[String] = []
	var tpl: Variant = day_kind_entry(day_kind).get("template", [])
	if tpl is Array:
		for b: Variant in (tpl as Array):
			out.append(String(b))
	return out


## Индекс дня недели, который считается выходным (schedule.weekend_weekday_index, 6 = воскресенье).
func weekend_weekday_index() -> int:
	return int(schedule.get("weekend_weekday_index", 6))


## Вид дня по индексу дня недели: выходной -> "weekend", иначе "weekday".
func day_kind_for_weekday(weekday_index: int) -> String:
	if weekday_index == weekend_weekday_index():
		return Unit.DAY_KIND_WEEKEND
	return Unit.DAY_KIND_WEEKDAY


## Правила приоритетов работ (data/work_priorities.json).
func work_priorities_cfg() -> Dictionary:
	return work_priorities


## Этап C: роли быстрого старта (data/work_priorities.json -> quick_start).
## Каждая роль: {"id", "title", "priorities": {work_type: 1..max}}. Пустой массив — ролей нет.
func work_quick_start_profiles() -> Array:
	var raw: Variant = work_priorities.get("quick_start", [])
	if raw is Array:
		return (raw as Array).duplicate(true)
	return []


## Роль быстрого старта для колониста с порядковым номером unit_index среди своих (0..N-1).
## Роли повторяются по кругу; {} — ролей нет.
func work_quick_start_profile(unit_index: int) -> Dictionary:
	var profiles: Array = work_quick_start_profiles()
	if profiles.is_empty():
		return {}
	return profiles[posmod(unit_index, profiles.size())] as Dictionary


## Список видов работ в порядке order (mining, construction, ...).
func work_type_ids() -> Array[String]:
	var out: Array[String] = []
	var order: Variant = work_priorities.get("order", [])
	if order is Array and not (order as Array).is_empty():
		for w: Variant in (order as Array):
			out.append(String(w))
		return out
	var keys: Array = (work_priorities.get("works", {}) as Dictionary).keys()
	keys.sort()
	for k: Variant in keys:
		out.append(String(k))
	return out


## Запись вида работы ({} — нет такого).
func work_type_entry(work_type: String) -> Dictionary:
	return (work_priorities.get("works", {}) as Dictionary).get(work_type, {}) as Dictionary


## Есть ли такой вид работы.
func has_work_type(work_type: String) -> bool:
	return not work_type_entry(work_type).is_empty()


## Заглавие вида работы (для UI).
func work_type_title(work_type: String) -> String:
	var e: Dictionary = work_type_entry(work_type)
	if e.is_empty():
		return ""
	return String(e.get("title", work_type))


## Приоритет по умолчанию (0 — выключено; иначе в диапазоне min..max).
func work_priority_default() -> int:
	var v: int = int(work_priorities.get("default", 0))
	if v == 0:
		return 0
	return clampi(v, work_priority_min(), work_priority_max())


func work_priority_min() -> int:
	return int(work_priorities.get("min", 1))


## Максимальный приоритет (4). Значение 0 — «выключено».
func work_priority_max() -> int:
	return maxi(1, int(work_priorities.get("max", 4)))


## Допустим ли приоритет value: 0 (выключено) или min..max.
func is_valid_priority(value: int) -> bool:
	return value == 0 or (value >= work_priority_min() and value <= work_priority_max())


## Требуемый навык вида работы ({} — требования нет).
func work_type_requires(work_type: String) -> Dictionary:
	return requires_of(work_type_entry(work_type))


## Пул имён колонистов (data/names.json).
func names_cfg() -> Dictionary:
	return names


## Список имён для пола gender ("male"/"female").
func names_for_gender(gender: String) -> Array[String]:
	var out: Array[String] = []
	var arr: Variant = names.get(gender, [])
	if arr is Array:
		for n: Variant in (arr as Array):
			out.append(String(n))
	return out


## Порядок полов (names.json gender_order, по умолчанию ["male", "female"]).
func gender_ids() -> Array[String]:
	var out: Array[String] = []
	var order: Variant = names.get("gender_order", [])
	if order is Array:
		for g: Variant in (order as Array):
			out.append(String(g))
	if out.is_empty():
		out.append("male")
		out.append("female")
	return out


## Визуальные константы (data/visual.json) — только для отрисовки.
func visual_cfg(key: String, default_value: Variant = null) -> Variant:
	if visual.has(key):
		return visual[key]
	return default_value


func combat_cfg() -> Dictionary:
	return combat


## Дефолтный навык и минимальный уровень для "requires" ({} — требования нет).
func requires_of(entry: Dictionary) -> Dictionary:
	var r: Variant = entry.get("requires", {})
	if r is Dictionary:
		return r as Dictionary
	return {}


## Есть ли в записи требование навыка (requires.skill не пуст).
func requires_skill(entry: Dictionary) -> String:
	return String(requires_of(entry).get("skill", ""))


func requires_level(entry: Dictionary) -> int:
	return int(requires_of(entry).get("min_level", 0))


## Проверка «уровень навыка достаточно высок» (правило уровня 0, п. 4.3).
func meets_requires(entry: Dictionary, unit_level: int) -> bool:
	var need: int = requires_level(entry)
	return unit_level >= need


## Текст отказа в формате "skill_too_low: intellectual 0 < 1".
func requires_failure(entry: Dictionary, unit_level: int) -> String:
	var skill: String = requires_skill(entry)
	if skill == "":
		return ""
	var need: int = requires_level(entry)
	if unit_level >= need:
		return ""
	return "skill_too_low: %s %d < %d" % [skill, unit_level, need]


## Навык, требуемый для работы в здании (work_requires), или {}.
func building_work_requires(type_id: String) -> Dictionary:
	var r: Variant = building_entry(type_id).get("work_requires", {})
	if r is Dictionary:
		return r as Dictionary
	return {}


## Технология tech_id ({} — нет такой).
func tech_entry(tech_id: String) -> Dictionary:
	var techs: Dictionary = tech_tree.get("techs", {}) as Dictionary
	return techs.get(tech_id, {}) as Dictionary


func tech_ids() -> Array[String]:
	var out: Array[String] = []
	for key: Variant in (tech_tree.get("techs", {}) as Dictionary).keys():
		out.append(String(key))
	out.sort()
	return out


## Общее ли дерево технологий для всех игроков (этап 5: shared: false).
func tech_shared() -> bool:
	return bool(tech_tree.get("shared", false))


# ---------- Этап 5: иконки навыков ----------

## Поле icon записи навыка (базовое имя файла, например "icon_skill_intellect").
## Отсортированный список идентификаторов навыков из data/skills.json.
func skill_ids() -> Array:
	var ids: Array = skills.keys()
	ids.sort()
	return ids


func skill_icon(skill_id: String) -> String:
	return String(skill_entry(skill_id).get("icon", ""))


## Префикс иконок фракции из factions.json ("" — люди, "dwarf_", "orc_").
func faction_icon_prefix(faction_id: String) -> String:
	return String(faction_entry(faction_id).get("icon_prefix", ""))


## Сколько еды нужно, чтобы прокормить население colony дней days (по colonists.json conversion).
func food_for_days(colony_population: int, days: float, type_id: String = "settler") -> float:
	var per_day: float = float(colonist_entry(type_id).get("consumption", 1.0))
	return maxf(float(colony_population) * per_day * days, 0.0)


# ---------------------------------------------------------------- Происхождения и трейты колонистов

func colonist_origin_entry(origin_id: String) -> Dictionary:
	return (colonist_origins.get("origins", {}) as Dictionary).get(origin_id, {}) as Dictionary


func colonist_origin_ids() -> Array[String]:
	var out: Array[String] = []
	var ids: Array = (colonist_origins.get("origins", {}) as Dictionary).keys()
	ids.sort()
	for key: Variant in ids:
		out.append(String(key))
	return out


func colonist_trait_entry(trait_id: String) -> Dictionary:
	return (colonist_origins.get("traits", {}) as Dictionary).get(trait_id, {}) as Dictionary


func colonist_trait_effect(trait_id: String, key: String, default_value: float = 0.0) -> float:
	var t: Dictionary = colonist_trait_entry(trait_id)
	var eff: Dictionary = t.get("effects", {}) as Dictionary
	return float(eff.get(key, default_value))


func colonist_base_free_points() -> int:
	var fp: Variant = colonist_origins.get("free_points", null)
	if fp != null:
		return int(fp)
	return int(colonist_entry("settler").get("free_points", 5))
