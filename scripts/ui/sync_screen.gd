extends Control
## Экран «Синхронизация» (v14): ЛОКАЛЬНАЯ синхронизация сохранений (папка), без облака
## и аккаунта. Показывает путь сохранений и папки синхронизации, статус (локальных/
## в синхронизации/последняя синхронизация), кнопку «Синхронизировать сейчас»
## (SyncService.sync_now), результат copied/updated/conflicts/errors; можно сменить
## папку синхронизации (SyncService.set_sync_dir; хранится в user://sync.cfg).
## Только UI + вызовы SyncService; сеть не имитируется.

signal back_pressed

const HudFx = preload("res://scripts/ui/hud_fx.gd")
const SYNC_PATH: String = "res://scripts/core/sync_service.gd"

var data: GameData = null
var _sync_script: GDScript = null
var _local_val: Label = null
var _sync_val: Label = null
var _default_val: Label = null
var _local_count: Label = null
var _sync_count: Label = null
var _last_sync: Label = null
var _mode: Label = null
var _path_edit: LineEdit = null
var _result: Label = null
var _errors: Label = null
var _notice: Label = null
var _sync_btn: Button = null
var _apply_btn: Button = null
var _reset_btn: Button = null
var _busy: bool = false


func setup(p_data: GameData) -> void:
	data = p_data
	_sync_script = load(SYNC_PATH) as GDScript if ResourceLoader.exists(SYNC_PATH) else null
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	refresh()


func _build() -> void:
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_right", 56)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)
	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	var head: HBoxContainer = HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	var tcol: VBoxContainer = VBoxContainer.new()
	tcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tcol.add_theme_constant_override("separation", 2)
	head.add_child(tcol)
	var title: Label = UiTheme.label("СИНХРОНИЗАЦИЯ СОХРАНЕНИЙ", 25, Color("#eaf6f1"))
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_x", 1)
	title.add_theme_constant_override("shadow_offset_y", 2)
	var df: Font = UiTheme.display_font()
	if df != null:
		title.add_theme_font_override("font", df)
	tcol.add_child(title)
	var sub: Label = UiTheme.label("Локальная синхронизация (папка) · без облака и аккаунта · файлы копируются между папкой сохранений и папкой синхронизации на этом компьютере или сетевом диске.", 12, Color("#d6e6e0"))
	sub.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	sub.add_theme_constant_override("shadow_offset_x", 1)
	sub.add_theme_constant_override("shadow_offset_y", 1)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tcol.add_child(sub)
	var back: Button = _btn("← Назад в меню", 176.0, false)
	back.pressed.connect(func() -> void: back_pressed.emit())
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(back)

	# --- Статус.
	var sp: PanelContainer = PanelContainer.new()
	sp.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.028, 0.06, 0.078, 0.94), Color(0.545, 0.863, 0.796, 0.28), 15, 16, 11, 12))
	root.add_child(sp)
	var sc: VBoxContainer = VBoxContainer.new()
	sc.add_theme_constant_override("separation", 5)
	sp.add_child(sc)
	sc.add_child(UiTheme.label("СОСТОЯНИЕ", 11, HudFx.C_MINT_DIM))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 4)
	sc.add_child(grid)
	_local_val = _kv(grid, "Папка сохранений (локально)")
	_sync_val = _kv(grid, "Папка синхронизации")
	_default_val = _kv(grid, "По умолчанию", 11)
	var counts: HBoxContainer = HBoxContainer.new()
	counts.add_theme_constant_override("separation", 18)
	sc.add_child(counts)
	_local_count = UiTheme.label("Локальных сохранений: —", 13, HudFx.C_TEXT)
	counts.add_child(_local_count)
	_sync_count = UiTheme.label("В папке синхронизации: —", 13, HudFx.C_TEXT)
	counts.add_child(_sync_count)
	_last_sync = UiTheme.label("Последняя синхронизация: —", 12, HudFx.C_DIM)
	counts.add_child(_last_sync)
	_mode = UiTheme.label("", 11, HudFx.C_DIM)
	_mode.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sc.add_child(_mode)

	# --- Выбор папки синхронизации.
	var pp: PanelContainer = PanelContainer.new()
	pp.add_theme_stylebox_override("panel", HudFx.panel_style(Color(0.028, 0.06, 0.078, 0.94), Color(1, 1, 1, 0.10), 15, 16, 10, 12))
	root.add_child(pp)
	var pc: VBoxContainer = VBoxContainer.new()
	pc.add_theme_constant_override("separation", 5)
	pp.add_child(pc)
	pc.add_child(UiTheme.label("ПАПКА СИНХРОНИЗАЦИИ (необязательно менять)", 11, HudFx.C_MINT_DIM))
	var prow: HBoxContainer = HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	pc.add_child(prow)
	_path_edit = LineEdit.new()
	_path_edit.custom_minimum_size = Vector2(0, 34)
	_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_path_edit.placeholder_text = "user://saves_sync"
	_path_edit.add_theme_font_size_override("font_size", 13)
	prow.add_child(_path_edit)
	_apply_btn = _btn("Применить папку", 150.0, false)
	_apply_btn.tooltip_text = "Сохранить путь папки синхронизации в user://sync.cfg (SyncService.set_sync_dir)"
	_apply_btn.pressed.connect(_on_apply_dir)
	prow.add_child(_apply_btn)
	_reset_btn = _btn("По умолчанию", 130.0, false)
	_reset_btn.tooltip_text = "Вернуть папку синхронизации по умолчанию (user://saves_sync)"
	_reset_btn.pressed.connect(_on_reset_dir)
	prow.add_child(_reset_btn)
	var phint: Label = UiTheme.label("Путь можно изменить на папку этой же машины или сетевой диск (например, C:/Users/…/Sync/PlanetColony). Это не облако: ничего не отправляется в интернет.", 11, HudFx.C_DIM)
	phint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(phint)

	# --- Действие и результат.
	var action_row: HBoxContainer = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	root.add_child(action_row)
	_sync_btn = _btn("Синхронизировать сейчас", 250.0, true)
	_sync_btn.tooltip_text = "Скопировать/обновить сохранения между локальной папкой и папкой синхронизации (SyncService.sync_now). Новее побеждает; проигравшие версии — в backups."
	_sync_btn.pressed.connect(_on_sync_pressed)
	action_row.add_child(_sync_btn)
	_notice = UiTheme.label("", 12, HudFx.C_DIM)
	_notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_notice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_notice.add_theme_constant_override("shadow_offset_x", 1)
	_notice.add_theme_constant_override("shadow_offset_y", 1)
	action_row.add_child(_notice)

	var rp: PanelContainer = PanelContainer.new()
	rp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rp.add_theme_stylebox_override("panel", HudFx.panel_style(Color("#0d1c25"), Color(1, 1, 1, 0.08), 14, 14, 10, 12))
	root.add_child(rp)
	var rc: VBoxContainer = VBoxContainer.new()
	rc.add_theme_constant_override("separation", 5)
	rp.add_child(rc)
	rc.add_child(UiTheme.label("РЕЗУЛЬТАТ ПОСЛЕДНЕЙ СИНХРОНИЗАЦИИ", 11, HudFx.C_MINT_DIM))
	_result = UiTheme.label("Синхронизация ещё не запускалась в этой сессии. Нажмите «Синхронизировать сейчас».", 13, HudFx.C_TEXT)
	_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(_result)
	_errors = UiTheme.label("", 12, UiTheme.WARN)
	_errors.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(_errors)
	var note: Label = UiTheme.label("Алгоритм: сравниваются метаданные сохранений; более новая версия копируется в другую папку, конфликтующая старая версия остаётся в backups. Одинаковые файлы пропускаются. Никаких сетевых запросов и имитации сети.", 11, HudFx.C_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rc.add_child(note)

	var hint: Label = UiTheme.label("Esc — назад · настройка папки хранится в user://sync.cfg", 11, Color("#cfe0da"))
	hint.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	root.add_child(hint)


func _kv(grid: GridContainer, key: String, size: int = 13) -> Label:
	var k: Label = UiTheme.label(key, size, HudFx.C_DIM)
	k.custom_minimum_size = Vector2(210, 0)
	k.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	grid.add_child(k)
	var v: Label = UiTheme.label("—", size, HudFx.C_TEXT)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	v.custom_minimum_size = Vector2(0, 0)
	grid.add_child(v)
	return v


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo and int((event as InputEventKey).keycode) == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		back_pressed.emit()


func _fmt_time(value: Variant) -> String:
	if value is int or value is float:
		var unix: int = int(value)
		if unix > 0:
			return Time.get_datetime_string_from_unix_time(unix, true)
		return "никогда"
	var s: String = str(value).strip_edges()
	return s if s != "" else "никогда"


func refresh() -> void:
	if _local_val == null:
		return
	if _sync_script == null:
		_local_val.text = "user://saves"
		_sync_val.text = "user://saves_sync (SyncService пока недоступен)"
		_default_val.text = "user://saves_sync"
		_local_count.text = "Локальных сохранений: —"
		_sync_count.text = "В папке синхронизации: —"
		_last_sync.text = "Последняя синхронизация: —"
		_mode.text = "Локальный режим (папка). Без облака/аккаунта."
		_sync_btn.disabled = true
		_apply_btn.disabled = true
		_reset_btn.disabled = true
		return
	_sync_btn.disabled = false
	_apply_btn.disabled = false
	_reset_btn.disabled = false
	var st: Dictionary = {}
	var res: Variant = _sync_script.call("status")
	if res is Dictionary:
		st = res as Dictionary
	var local_dir: String = String(st.get("local_dir", "user://saves"))
	var sync_dir: String = String(st.get("sync_dir", st.get("default_sync_dir", "user://saves_sync")))
	_local_val.text = local_dir
	_sync_val.text = sync_dir
	_default_val.text = String(st.get("default_sync_dir", "user://saves_sync"))
	_local_count.text = "Локальных сохранений: %d" % int(st.get("local_saves", 0))
	_sync_count.text = "В папке синхронизации: %d" % int(st.get("sync_saves", 0))
	_last_sync.text = "Последняя синхронизация: %s" % _fmt_time(st.get("last_sync", ""))
	var configured: bool = bool(st.get("configured", false))
	_mode.text = "Режим: локальная папка (без облака и аккаунта). %s%s" % [
		("Путь синхронизации задан вручную (user://sync.cfg)." if configured else "Используется путь по умолчанию."),
		(" Ошибка: " + String(st.get("last_error", ""))) if String(st.get("last_error", "")) != "" else ""]
	if _path_edit != null and not _path_edit.has_focus():
		_path_edit.text = sync_dir


func _on_apply_dir() -> void:
	if _sync_script == null:
		return
	var path: String = _path_edit.text.strip_edges()
	if path == "":
		_notice.text = "Введите путь папки синхронизации."
		_notice.add_theme_color_override("font_color", UiTheme.WARN)
		return
	var ok: bool = bool(_sync_script.call("set_sync_dir", path))
	_notice.text = ("Папка синхронизации сохранена в user://sync.cfg: " + path) if ok else "Не удалось сохранить путь синхронизации. Проверьте путь."
	_notice.add_theme_color_override("font_color", HudFx.C_MINT if ok else UiTheme.WARN)
	refresh()


func _on_reset_dir() -> void:
	if _sync_script == null:
		return
	if _sync_script.has_method("reset_sync_dir"):
		_sync_script.call("reset_sync_dir")
	_notice.text = "Возвращена папка синхронизации по умолчанию."
	_notice.add_theme_color_override("font_color", HudFx.C_MINT)
	refresh()


func _on_sync_pressed() -> void:
	if _sync_script == null or _busy:
		return
	_busy = true
	_sync_btn.disabled = true
	_sync_btn.text = "Синхронизация…"
	_notice.text = "Копирование сохранений…"
	_notice.add_theme_color_override("font_color", HudFx.C_DIM)
	await get_tree().process_frame
	var res: Variant = _sync_script.call("sync_now")
	var r: Dictionary = res as Dictionary if res is Dictionary else {}
	_busy = false
	_sync_btn.disabled = false
	_sync_btn.text = "Синхронизировать сейчас"
	var ok: bool = bool(r.get("ok", false))
	var copied: int = int(r.get("copied", 0))
	var updated: int = int(r.get("updated", 0))
	var conflicts: Variant = r.get("conflicts", 0)
	var conflicts_n: int = (conflicts as Array).size() if conflicts is Array else int(conflicts)
	var errs: Array = r.get("errors", []) as Array
	var copied_to_sync: int = int(r.get("copied_to_sync", 0))
	var copied_to_local: int = int(r.get("copied_to_local", 0))
	var updated_sync: int = int(r.get("updated_sync", 0))
	var updated_local: int = int(r.get("updated_local", 0))
	var backed: Array = r.get("backed_up", []) as Array
	var last_str: String = _fmt_time(r.get("last_sync", ""))
	_result.text = "Готово: скопировано %d (в синхронизацию %d, локально %d), обновлено %d (в синхронизацию %d, локально %d), конфликтов %d, ошибок %d.%s" % [
		copied, copied_to_sync, copied_to_local, updated, updated_sync, updated_local, conflicts_n, errs.size(),
		(" Резервные копии: %d." % backed.size()) if not backed.is_empty() else ""]
	_errors.text = ("Ошибки: " + "; ".join(PackedStringArray(errs))) if not errs.is_empty() else ""
	_notice.text = ("Синхронизация завершена · " + last_str) if ok else "Синхронизация завершена с ошибками. Подробности ниже."
	_notice.add_theme_color_override("font_color", HudFx.C_MINT if ok else UiTheme.WARN)
	refresh()
	if _path_edit != null:
		_path_edit.text = _sync_val.text


func _btn(text_value: String, width: float, accent: bool) -> Button:
	var b: Button = Button.new()
	b.text = text_value
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(width, 38)
	b.add_theme_font_size_override("font_size", 13)
	b.tooltip_text = text_value
	if accent:
		HudFx.accent_button(b, 14)
	else:
		HudFx.outline_button(b, 13)
	HudFx.wire_button(b)
	return b
