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

func tick_rate() -> int:
	return maxi(1, int((config.get("tick", {}) as Dictionary).get("rate", 10)))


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
