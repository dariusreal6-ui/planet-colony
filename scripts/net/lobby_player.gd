class_name LobbyPlayer
extends RefCounted
## Участник лобби кооператива: ник, выбранная фракция, готовность.
## local = true — слот этого компьютера (в полноценной сети локальным будет только свой слот).

var id: int = 0
var nickname: String = "Игрок"
var faction: String = "human"
var ready: bool = false
var is_host: bool = false
var local: bool = true
