class_name LobbyState
extends RefCounted
## Состояние лобби кооператива (2–4 игрока): слоты, фракции, готовность.
## Шина сети пока нет (этап 7): слоты создаются локально, но модель уже готова
## к синхронизации — те же данные пойдут по сети.

const MAX_PLAYERS: int = 4

var players: Array[LobbyPlayer] = []
var next_id: int = 1


func add_player(nickname: String, faction: String = "human", is_host: bool = false, local: bool = true) -> LobbyPlayer:
	if players.size() >= MAX_PLAYERS:
		return null
	var p: LobbyPlayer = LobbyPlayer.new()
	p.id = next_id
	next_id += 1
	p.nickname = nickname
	p.faction = faction
	p.is_host = is_host
	p.local = local
	p.ready = false
	players.append(p)
	return p


func remove_player(player_id: int) -> bool:
	for i: int in range(players.size()):
		if players[i].id == player_id:
			players.remove_at(i)
			return true
	return false


func get_player(player_id: int) -> LobbyPlayer:
	for p: LobbyPlayer in players:
		if p.id == player_id:
			return p
	return null


func set_faction(player_id: int, faction: String) -> bool:
	var p: LobbyPlayer = get_player(player_id)
	if p == null:
		return false
	p.faction = faction
	return true


func set_ready(player_id: int, ready: bool) -> void:
	var p: LobbyPlayer = get_player(player_id)
	if p != null:
		p.ready = ready


func count() -> int:
	return players.size()


func all_ready() -> bool:
	if players.is_empty():
		return false
	for p: LobbyPlayer in players:
		if not p.ready:
			return false
	return true


func host() -> LobbyPlayer:
	for p: LobbyPlayer in players:
		if p.is_host:
			return p
	if players.is_empty():
		return null
	return players[0]


## Можно ли стартовать матч: есть хотя бы один игрок и все готовы.
func can_start() -> bool:
	return not players.is_empty() and all_ready()


## Фракции, выбранные участниками (в порядке появления).
func factions_used() -> Array[String]:
	var out: Array[String] = []
	for p: LobbyPlayer in players:
		if not out.has(p.faction):
			out.append(p.faction)
	return out


## Снимок лобби для сети (сеть этапа 7): только сериализуемые данные, без ссылок на объекты.
func to_dict() -> Dictionary:
	var arr: Array = []
	for p: LobbyPlayer in players:
		arr.append({
			"id": p.id,
			"nickname": p.nickname,
			"faction": p.faction,
			"ready": p.ready,
			"is_host": p.is_host,
			"local": p.local,
		})
	return {"players": arr, "next_id": next_id, "max_players": MAX_PLAYERS}


## Восстановить лобби из сетевого снимка (клиент). Флаг local у клиента
## переопределяется NetManager по его собственному player_id.
static func from_dict(d: Dictionary) -> LobbyState:
	var s: LobbyState = LobbyState.new()
	s.players.clear()
	var raw_players: Array = d.get("players", []) as Array
	var max_id: int = 0
	for item: Variant in raw_players:
		if not (item is Dictionary):
			continue
		var raw: Dictionary = item as Dictionary
		var p: LobbyPlayer = LobbyPlayer.new()
		p.id = int(raw.get("id", 0))
		p.nickname = String(raw.get("nickname", "Игрок"))
		p.faction = String(raw.get("faction", "human"))
		p.ready = bool(raw.get("ready", false))
		p.is_host = bool(raw.get("is_host", false))
		p.local = bool(raw.get("local", false))
		max_id = maxi(max_id, p.id)
		s.players.append(p)
	s.next_id = maxi(int(d.get("next_id", max_id + 1)), max_id + 1)
	return s
