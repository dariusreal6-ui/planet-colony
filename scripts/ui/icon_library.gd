class_name IconLibrary
extends RefCounted
## Доступ к иконкам фракций (assets/icons/<папка>/<имя>.png, этап 4).
## У фракций разные наборы иконок, поэтому поиск идёт с запасным вариантом:
## своя фракция -> «люди» (самый полный набор) -> null.
## Текстуры кэшируются, чтобы не читать диск каждый кадр.

const ICON_DIR: String = "res://assets/icons"
## id фракции из factions.json -> папка с иконками.
const FOLDERS: Dictionary = {"human": "humans", "dwarf": "dwarves", "orc": "orcs"}
const FALLBACK_FOLDER: String = "humans"
## Не у всех фракций есть одинаковая иконка: подменяем ближайшей по смыслу.
const ALIASES: Dictionary = {
	"icon_pickup": ["icon_pickup", "icon_skill_construction"],
}

static var _cache: Dictionary = {}


static func folder_for(faction_id: String) -> String:
	return String(FOLDERS.get(faction_id, FALLBACK_FOLDER))


## Путь к существующему файлу иконки ("" — не нашли).
static func icon_path(faction_id: String, icon_name: String) -> String:
	var names: Array = ALIASES.get(icon_name, [icon_name]) as Array
	for n: Variant in names:
		var name_now: String = String(n)
		var own: String = "%s/%s/%s.png" % [ICON_DIR, folder_for(faction_id), name_now]
		if ResourceLoader.exists(own):
			return own
		var fallback: String = "%s/%s/%s.png" % [ICON_DIR, FALLBACK_FOLDER, name_now]
		if ResourceLoader.exists(fallback):
			return fallback
	return ""


## Текстура иконки или null, если её нет ни у фракции, ни в запасном наборе.
static func texture(faction_id: String, icon_name: String) -> Texture2D:
	var path: String = icon_path(faction_id, icon_name)
	if path == "":
		return null
	if _cache.has(path):
		return _cache[path] as Texture2D
	var tex: Texture2D = load(path) as Texture2D
	_cache[path] = tex
	return tex
