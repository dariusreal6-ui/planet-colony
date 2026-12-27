class_name LobbyScreen
extends Control

## Локатор автозагрузки Net (preload: работает и там, где autoload-имя/class_name не резолвятся).
const NetRefHelper = preload("res://scripts/net/net_ref.gd")
const HudFx = preload("res://scripts/ui/hud_fx.gd")
## Экран лобби кооператива: слоты игроков, выбор фракций, готовность и старт.
## Читает LobbyState (модель из scripts/net) и меняет её через методы модели —
## LobbyState уже готов к тому, чтобы эта же модель пришла по сети на этапе 7.

signal back_pressed
signal start_requested
signal add_bot_requested
## Сетевой режим (этап 7): изменения готовности/фракции уходят хосту запросом,
## а не меняют локальную модель напрямую. В локальном режиме сигналы не используются.
signal ready_requested(ready: bool)
signal faction_requested(faction: String)

const SLOT_HEIGHT: int = 56

var lobby: LobbyState = null
var data: GameData = null
## Id локального игрока: только он может менять свою фракцию и готовность.
var local_player_id: int = 0
## true — лобби синхронизируется по сети (хост авторитетен, клиент ждёт хоста).
var network_mode: bool = false

var _title: Label = null
var _subtitle: Label = null
var _slots: VBoxContainer = null
var _faction_detail: VBoxContainer = null
var _start_btn: Button = null
var _bot_btn: Button = null
var _error: Label = null
var _net_status: Label = null


func setup(p_lobby: LobbyState, p_data: GameData, p_local_player_id: int, p_network_mode: bool = false) -> void:
	lobby = p_lobby
	data = p_data
	local_player_id = p_local_player_id
	network_mode = p_network_mode


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	UiTheme.apply_menu_theme(self)
	UiTheme.add_backdrop(self, "screen")
	if lobby == null:
		lobby = LobbyState.new()
	if data == null:
		data = GameData.get_instance()

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 32)
	margin.add_theme_constant_override("margin_bottom", 32)
	add_child(margin)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	margin.add_child(root)

	_title = UiTheme.heading("Лобби кооператива", 32, UiTheme.IVORY)
	root.add_child(_title)
	root.add_child(UiTheme.tagline("Общее знамя · Хроники колонии", 13, Color("#cdbb94")))

	_subtitle = UiTheme.label("", 15, UiTheme.TEXT_DIM)
	root.add_child(_subtitle)

	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override("separation", 20)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(columns)

	# --- Левая колонка: слоты игроков ---
	var left: PanelContainer = PanelContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.3
	left.add_theme_stylebox_override("panel", HudFx.shield_style(false, 18, 14, 12))
	columns.add_child(left)
	_slots = VBoxContainer.new()
	_slots.add_theme_constant_override("separation", 10)
	left.add_child(_slots)
	UiTheme.add_panel_frame(left)

	# --- Правая колонка: описание выбранной фракции ---
	var right: PanelContainer = PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_stylebox_override("panel", HudFx.shield_style(false, 18, 14, 12))
	columns.add_child(right)
	_faction_detail = VBoxContainer.new()
	_faction_detail.add_theme_constant_override("separation", 10)
	right.add_child(_faction_detail)
	UiTheme.add_panel_frame(right)

	_error = UiTheme.label("", 15, UiTheme.WARN)
	root.add_child(_error)

	_net_status = UiTheme.label("", 15, UiTheme.ACCENT)
	_net_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_net_status)

	var buttons: HBoxContainer = HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	root.add_child(buttons)

	var back_btn: Button = UiTheme.button("Назад", 44)
	back_btn.custom_minimum_size = Vector2(160, 44)
	HudFx.outline_button(back_btn, 14)
	back_btn.pressed.connect(func() -> void: back_pressed.emit())
	buttons.add_child(back_btn)

	_bot_btn = UiTheme.button("Добавить игрока (заглушка)", 44)
	_bot_btn.custom_minimum_size = Vector2(300, 44)
	HudFx.outline_button(_bot_btn, 14)
	_bot_btn.pressed.connect(func() -> void: add_bot_requested.emit())
	buttons.add_child(_bot_btn)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)

	_start_btn = UiTheme.button("Начать игру", 44)
	_start_btn.custom_minimum_size = Vector2(220, 44)
	HudFx.accent_button(_start_btn, 15)
	_start_btn.pressed.connect(func() -> void: start_requested.emit())
	buttons.add_child(_start_btn)

	refresh()


## Перерисовать слоты и состояние кнопок по текущей LobbyState.
func refresh() -> void:
	if _slots == null:
		return
	for child: Node in _slots.get_children():
		_slots.remove_child(child)
		child.queue_free()

	_title.text = "Лобби кооператива"
	var host_player: LobbyPlayer = lobby.host()
	_subtitle.text = "Хост: %s   •   игроков: %d из %d   •   выберите фракцию и нажмите «Готов»" % [
		host_player.nickname if host_player != null else "—", lobby.count(), LobbyState.MAX_PLAYERS]
	var net: Node = NetRefHelper.get_net()
	var net_port: int = int(net.port) if net != null else 7777
	var is_net_host: bool = network_mode and net != null and bool(net.is_host())
	var is_net_client: bool = network_mode and not is_net_host
	if is_net_client and lobby.count() == 0:
		_subtitle.text = "Подключение к лобби хоста…"

	for p: LobbyPlayer in lobby.players:
		_slots.add_child(_build_slot(p))

	# Пустые слоты, чтобы было видно, что мест четыре.
	for i: int in range(LobbyState.MAX_PLAYERS - lobby.count()):
		var empty: Label = UiTheme.label("— свободный слот —", 15, Color(UiTheme.TEXT_DIM, 0.5))
		empty.custom_minimum_size = Vector2(0, SLOT_HEIGHT)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_slots.add_child(empty)

	_refresh_faction_detail()

	# --- Сетевой режим: кнопки и подсказки ---
	if _bot_btn != null:
		_bot_btn.visible = not network_mode
	if _net_status != null:
		_net_status.visible = network_mode
		if network_mode:
			if is_net_host:
				_net_status.text = "Сеть: вы хост (ENet, порт %d). Игроков: %d. %s" % [
					net_port, lobby.count(),
					"Можно начинать." if lobby.count() >= 2 and lobby.can_start() else "Ждём второго игрока и готовность."]
			else:
				_net_status.text = "Сеть: вы клиент. Ожидание хоста…" if lobby.count() > 0 else "Сеть: подключение к хосту…"
		_net_status.add_theme_color_override("font_color", UiTheme.ACCENT if not is_net_client else UiTheme.TEXT_DIM)

	if network_mode:
		if is_net_host:
			_start_btn.visible = true
			_start_btn.disabled = not (lobby.can_start() and lobby.count() >= 2)
		else:
			_start_btn.visible = false
			_start_btn.disabled = true
	else:
		_start_btn.visible = true
		_start_btn.disabled = not lobby.can_start()

	if network_mode and is_net_client:
		_error.text = "" if lobby.count() > 0 else "Подключение…"
	elif network_mode and is_net_host and lobby.count() < 2:
		_error.text = "Ожидание второго игрока: подключите клиента к порту %d" % net_port
	else:
		_error.text = "" if lobby.can_start() or lobby.count() == 0 else "Ждём, пока все игроки подтвердят готовность"


func _build_slot(p: LobbyPlayer) -> Control:
	var is_local: bool = p.id == local_player_id
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, SLOT_HEIGHT)
	var border: Color = data.faction_color(p.faction)
	panel.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.10, 0.078, 0.055, 0.96), Color(0.784, 0.639, 0.353, 0.55) if is_local else Color(0.784, 0.639, 0.353, 0.22), 7, 12, 5, 6))

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	# Цветной маркер фракции.
	var swatch: ColorRect = ColorRect.new()
	swatch.color = border.lerp(UiTheme.ACCENT, 0.25)
	swatch.custom_minimum_size = Vector2(6, 32)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(swatch)

	var name_col: VBoxContainer = VBoxContainer.new()
	name_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_col)
	var name_text: String = p.nickname + ("  (хост)" if p.is_host else "") + ("  — вы" if is_local else "")
	name_col.add_child(UiTheme.label(name_text, 17, UiTheme.TEXT))
	name_col.add_child(UiTheme.label(data.faction_title(p.faction), 14, UiTheme.TEXT_DIM))

	# Выбор фракции: только для локального игрока.
	var picker: OptionButton = OptionButton.new()
	picker.custom_minimum_size = Vector2(170, 38)
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var faction_ids: Array[String] = data.faction_ids()
	for fid: String in faction_ids:
		picker.add_item(data.faction_title(fid))
	var current_idx: int = faction_ids.find(p.faction)
	if current_idx >= 0:
		picker.select(current_idx)
	picker.disabled = not is_local
	picker.item_selected.connect(func(index: int) -> void: _on_faction_chosen(p.id, index))
	row.add_child(picker)

	var ready_btn: Button = UiTheme.button("Готов" if not p.ready else "Готов ✓", 38)
	ready_btn.custom_minimum_size = Vector2(130, 38)
	ready_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ready_btn.disabled = not is_local
	ready_btn.toggle_mode = false
	if p.ready:
		HudFx.gilt_button(ready_btn, 13)
	else:
		HudFx.outline_button(ready_btn, 13)
	ready_btn.pressed.connect(func() -> void: _on_ready_toggled(p.id))
	row.add_child(ready_btn)

	return panel


func _on_faction_chosen(player_id: int, index: int) -> void:
	var faction_ids: Array[String] = data.faction_ids()
	if index < 0 or index >= faction_ids.size():
		return
	if network_mode:
		# Сетевой режим: хост авторитетен — отправляем запрос, ждём новый снапшот.
		if player_id == local_player_id:
			faction_requested.emit(faction_ids[index])
		return
	lobby.set_faction(player_id, faction_ids[index])
	refresh()


func _on_ready_toggled(player_id: int) -> void:
	var p: LobbyPlayer = lobby.get_player(player_id)
	if p == null:
		return
	if network_mode:
		if player_id == local_player_id:
			ready_requested.emit(not p.ready)
		return
	lobby.set_ready(player_id, not p.ready)
	refresh()


func _refresh_faction_detail() -> void:
	for child: Node in _faction_detail.get_children():
		_faction_detail.remove_child(child)
		child.queue_free()

	var me: LobbyPlayer = lobby.get_player(local_player_id)
	if me == null:
		_faction_detail.add_child(UiTheme.label("Выберите слот", 18, UiTheme.TEXT_DIM))
		return
	var entry: Dictionary = data.faction_entry(me.faction)
	var ftitle: Label = UiTheme.heading(data.faction_title(me.faction), 26, UiTheme.ACCENT_HOT, false)
	_faction_detail.add_child(ftitle)
	var desc: Label = UiTheme.label(String(entry.get("description", "")), 15, UiTheme.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_faction_detail.add_child(desc)

	var bonus: Dictionary = entry.get("bonus", {}) as Dictionary
	if not bonus.is_empty():
		_faction_detail.add_child(UiTheme.label("Бонус фракции", 18, UiTheme.ACCENT))
		var bonus_title: Label = UiTheme.label(String(bonus.get("title", "")), 17, UiTheme.TEXT)
		_faction_detail.add_child(bonus_title)
		var bonus_text: Label = UiTheme.label(String(bonus.get("text", "")), 15, UiTheme.TEXT_DIM)
		bonus_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_faction_detail.add_child(bonus_text)
		var note: String = "Бонусы пока выключены и будут включены позже." if not data.faction_bonuses_active() else ""
		if note != "":
			var note_label: Label = UiTheme.label(note, 14, UiTheme.WARN)
			note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_faction_detail.add_child(note_label)
