class_name TechnologyEffects
extends RefCounted
## Числовые эффекты изученных технологий (этап «исследования влияют на геймплей»).
##
## Единственный источник чисел — поле "effects" в data/tech_tree.json:
##     "effects": {"wood_yield_mult": 1.25, "build_speed_mult": 1.15}
## Схема:
##   МНОЖИТЕЛИ (перемножаются между технологиями игрока):
##     wood_yield_mult      — добыча дерева на гексах (GatherSystem);
##     ore_mult             — добыча руды (iron / metal / coal) в гексах и рудниках;
##     sawmill_output_mult  — выход рецептов лесопилки (ProductionSystem);
##     farm_output_mult     — выход еды на ферме (ProductionSystem);
##     research_output_mult — выход очков research из отчётов центра (ProductionSystem);
##     craft_yield_mult     — выход всех рецептов мастерской (ProductionSystem);
##     cookhouse_output_mult — выход рецептов поварни (ProductionSystem);
##     leather_yield_mult   — выход выделки шкур tan_hides (ProductionSystem);
##     tavern_joy_bonus     — множитель радости от пиршественных блюд/напитков (NeedsSystem);
##     build_speed_mult     — скорость строительных работ (ConstructionSystem);
##     research_speed_mult  — скорость изучения технологий (ResearchSystem).
##     melee_damage_mult    — урон ближнего боя (Unit.stats/CombatSystem, v16);
##     ranged_damage_mult   — урон дальнего боя (оружие с damage_skill "shooting", v16).
##   АДДИТИВНЫЕ БОНУСЫ (суммируются между технологиями игрока):
##     craft_quality_bonus  — прибавка к качеству изделий мастерской (ProductionSystem).
##     (качество умножает выход рецепта — существующая механика ProjectSystem).
##     armor_add            — +N брони всем юнитам игрока (Unit.stats, v16);
##     combat_accuracy_add  — +N к броску попадания (Unit.stats accuracy, v16);
##     combat_evasion_add   — +N к сложности попадания по юниту (Unit.stats evasion, v16).
##
## Все функции только ЧИТАЮТ WorldState.techs (и data/tech_tree.json) и ничего не
## меняют в мире: state_hash не затрагивается сверх уже существующего учёта techs.
## Без мира (world == null) множители равны 1.0, бонусы — 0.0; это позволяет
## использовать функции как чистые и тестировать их без полноценной симуляции.

const MULTIPLIER_KEYS: Array[String] = [
	"wood_yield_mult",
	"ore_mult",
	"sawmill_output_mult",
	"farm_output_mult",
	"research_output_mult",
	"craft_yield_mult",
	"build_speed_mult",
	"research_speed_mult",
	"forage_yield_mult",
	"hunt_yield_mult",
	"cookhouse_output_mult",
	"leather_yield_mult",
	"tavern_joy_bonus",
	"melee_damage_mult",
	"ranged_damage_mult",
]
const ADDITIVE_KEYS: Array[String] = ["craft_quality_bonus", "armor_add", "combat_accuracy_add", "combat_evasion_add"]

## Ресурсы, на добычу которых действует ore_mult (рудники и гексы).
const ORE_RESOURCES: Array[String] = ["iron", "metal", "coal"]


## Сырой словарь effects технологии ({} — нет технологии/эффектов).
static func effects_of(tech_id: String, data: GameData = null) -> Dictionary:
	var d: GameData = data if data != null else GameData.get_instance()
	if d == null:
		return {}
	var raw: Variant = d.tech_entry(tech_id).get("effects", {})
	if raw is Dictionary:
		return raw as Dictionary
	return {}


## Изучена ли технология и объявлены ли у неё эффекты.
static func has_effect(world: WorldState, player_id: int, tech_id: String, data: GameData = null) -> bool:
	if world == null or not world.has_tech(tech_id, player_id):
		return false
	return not effects_of(tech_id, data).is_empty()


## Итоговый множитель ключа по всем изученным технологиям игрока (произведение).
## Нет технологий/ключа -> 1.0. Нечисловые значения игнорируются.
static func multiplier(world: WorldState, player_id: int, key: String, data: GameData = null) -> float:
	if world == null or key == "":
		return 1.0
	var total: float = 1.0
	var techs: Dictionary = world.techs.get(player_id, {}) as Dictionary
	var ids: Array = techs.keys()
	ids.sort()
	for raw_id: Variant in ids:
		var tid: String = String(raw_id)
		if not world.has_tech(tid, player_id):
			continue
		var raw: Variant = effects_of(tid, data).get(key, null)
		if typeof(raw) != TYPE_FLOAT and typeof(raw) != TYPE_INT:
			continue
		total *= float(raw)
	return total


## Итоговый аддитивный бонус ключа по всем изученным технологиям игрока (сумма).
## Нет технологий/ключа -> 0.0.
static func bonus(world: WorldState, player_id: int, key: String, data: GameData = null) -> float:
	if world == null or key == "":
		return 0.0
	var total: float = 0.0
	var techs: Dictionary = world.techs.get(player_id, {}) as Dictionary
	var ids: Array = techs.keys()
	ids.sort()
	for raw_id: Variant in ids:
		var tid: String = String(raw_id)
		if not world.has_tech(tid, player_id):
			continue
		var raw: Variant = effects_of(tid, data).get(key, null)
		if typeof(raw) != TYPE_FLOAT and typeof(raw) != TYPE_INT:
			continue
		total += float(raw)
	return total


# ---------------------------------------------------------------- Удобные обёртки

static func wood_yield_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "wood_yield_mult", data)


static func ore_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "ore_mult", data)


static func farm_output_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "farm_output_mult", data)


static func craft_yield_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "craft_yield_mult", data)


static func craft_quality_bonus(world: WorldState, player_id: int, data: GameData = null) -> float:
	return bonus(world, player_id, "craft_quality_bonus", data)


static func build_speed_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "build_speed_mult", data)


static func research_speed_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "research_speed_mult", data)


static func research_output_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "research_output_mult", data)


# ---------------------------------------------------------------- v16: боевые эффекты технологий

## Множитель урона ближнего боя (metallurgy/blacksmithing/tools и др.).
static func melee_damage_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "melee_damage_mult", data)


## Множитель урона дальнего боя (оружие с damage_skill "shooting"; охота).
static func ranged_damage_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "ranged_damage_mult", data)


## Прибавка к броске попадания (суммируется по технологиям).
static func combat_accuracy_add(world: WorldState, player_id: int, data: GameData = null) -> float:
	return bonus(world, player_id, "combat_accuracy_add", data)


## Прибавка к уклонению (суммируется по технологиям).
static func combat_evasion_add(world: WorldState, player_id: int, data: GameData = null) -> float:
	return bonus(world, player_id, "combat_evasion_add", data)


## Прибавка к броне (суммируется по технологиям).
static func armor_add(world: WorldState, player_id: int, data: GameData = null) -> float:
	return bonus(world, player_id, "armor_add", data)


## Единая точка входа для Unit.stats: бонусы/множители боя игрока владельца юнита.
## Возвращает {"damage_mult", "accuracy_add", "evasion_add", "armor_add"}.
## damage_skill — навык оружия ("melee" / "shooting"); без мира — нейтральные значения.
static func combat_bonuses(world: WorldState, player_id: int, damage_skill: String = "melee", data: GameData = null) -> Dictionary:
	var mult: float = 1.0
	if damage_skill == "shooting":
		mult = ranged_damage_mult(world, player_id, data)
	else:
		mult = melee_damage_mult(world, player_id, data)
	return {
		"damage_mult": mult,
		"accuracy_add": combat_accuracy_add(world, player_id, data),
		"evasion_add": combat_evasion_add(world, player_id, data),
		"armor_add": armor_add(world, player_id, data),
	}


## Бонус сбора ягод (GatherSystem) и добычи с зайцев (WildlifeSystem).
static func forage_yield_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "forage_yield_mult", data)


static func hunt_yield_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "hunt_yield_mult", data)


## Бонус поварни (технология «Кулинария»).
static func cookhouse_output_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "cookhouse_output_mult", data)


## Бонус выделки шкур (технология «Кожевенное дело»).
static func leather_yield_mult(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "leather_yield_mult", data)


## Бонус радости от пиршественных блюд и напитков (технология «Пиршество»).
static func tavern_joy_bonus(world: WorldState, player_id: int, data: GameData = null) -> float:
	return multiplier(world, player_id, "tavern_joy_bonus", data)


## Множитель добычи конкретного ресурса на гексе/в руднике.
## wood -> wood_yield_mult; iron/metal/coal -> ore_mult; остальные — 1.0.
static func gather_mult(world: WorldState, player_id: int, resource_id: String, data: GameData = null) -> float:
	if resource_id == "wood":
		return wood_yield_mult(world, player_id, data)
	if ORE_RESOURCES.has(resource_id):
		return ore_mult(world, player_id, data)
	if resource_id == "berries":
		return forage_yield_mult(world, player_id, data)
	return 1.0


## Множитель выхода рецепта с учётом типа здания, где он выполняется:
##   farm -> farm_output_mult; research_center -> research_output_mult;
##   workshop -> craft_yield_mult; sawmill -> sawmill_output_mult;
##   cookhouse -> cookhouse_output_mult; tan_hides -> leather_yield_mult.
## Неизвестный рецепт/здание -> 1.0.
static func recipe_output_mult(world: WorldState, player_id: int, recipe_id: String, data: GameData = null) -> float:
	if world == null or recipe_id == "":
		return 1.0
	var d: GameData = data if data != null else GameData.get_instance()
	if d == null:
		return 1.0
	var building: String = String(d.recipe_entry(recipe_id).get("building", ""))
	if recipe_id == "tan_hides":
		return leather_yield_mult(world, player_id, data)
	match building:
		"farm":
			return farm_output_mult(world, player_id, data)
		"research_center":
			return research_output_mult(world, player_id, data)
		"workshop":
			# Экипировка всегда крафтится по 1 предмету: craft_yield_mult действует только на
			# материалы (доски/слитки), иначе «Инструменты» давали бы 1.1 топора/кирки.
			var out: Dictionary = d.recipe_entry(recipe_id).get("output", {}) as Dictionary
			var out_keys: Array = out.keys()
			out_keys.sort()
			if not out_keys.is_empty() and not d.item_entry(String(out_keys[0])).is_empty():
				return 1.0
			return craft_yield_mult(world, player_id, data)
		"sawmill":
			return multiplier(world, player_id, "sawmill_output_mult", data)
		"cookhouse":
			return cookhouse_output_mult(world, player_id, data)
	return 1.0


## Прибавка к качеству рецепта: craft_quality_bonus действует только на мастерскую.
static func recipe_quality_bonus(world: WorldState, player_id: int, recipe_id: String, data: GameData = null) -> float:
	if world == null or recipe_id == "":
		return 0.0
	var d: GameData = data if data != null else GameData.get_instance()
	if d == null:
		return 0.0
	if String(d.recipe_entry(recipe_id).get("building", "")) != "workshop":
		return 0.0
	return craft_quality_bonus(world, player_id, data)


# ---------------------------------------------------------------- Подписи для UI

## Человекочитаемое название ключа эффекта (для подсказок древа/панели науки).
static func effect_title(key: String) -> String:
	match key:
		"wood_yield_mult":
			return "добыча дерева"
		"sawmill_output_mult":
			return "выход лесопилки"
		"ore_mult":
			return "добыча руды"
		"farm_output_mult":
			return "выход еды на ферме"
		"research_output_mult":
			return "очки исследований из отчётов"
		"craft_yield_mult":
			return "выход мастерской"
		"craft_quality_bonus":
			return "качество изделий мастерской"
		"build_speed_mult":
			return "скорость стройки"
		"research_speed_mult":
			return "скорость исследований"
		"forage_yield_mult":
			return "сбор ягод"
		"hunt_yield_mult":
			return "добыча с охоты"
		"cookhouse_output_mult":
			return "выход еды в поварне"
		"leather_yield_mult":
			return "выход кожи при выделке"
		"tavern_joy_bonus":
			return "радость от пиршества"
		"melee_damage_mult":
			return "урон ближнего боя"
		"ranged_damage_mult":
			return "урон дальнего боя"
		"armor_add":
			return "броня воинов"
		"combat_accuracy_add":
			return "меткость в бою"
		"combat_evasion_add":
			return "уклонение в бою"
	return key


## Текст эффекта с числом: "скорость исследований +25%" / "качество изделий мастерской +0.10".
static func effect_text(key: String, value: float) -> String:
	if key == "craft_quality_bonus":
		return "%s +%.2f" % [effect_title(key), value]
	if key == "armor_add" or key == "combat_accuracy_add" or key == "combat_evasion_add":
		return "%s +%d" % [effect_title(key), roundi(value)]
	var pct: int = roundi((value - 1.0) * 100.0)
	return "%s %+d%%" % [effect_title(key), pct]


## Текст для unlock-токена "effect:<key>" конкретной технологии.
static func unlock_effect_text(entry: Dictionary, key: String) -> String:
	var effects: Dictionary = entry.get("effects", {}) as Dictionary
	var raw: Variant = effects.get(key, null)
	if typeof(raw) == TYPE_FLOAT or typeof(raw) == TYPE_INT:
		return effect_text(key, float(raw))
	return effect_title(key)
