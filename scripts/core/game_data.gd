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
