# Этап 7: реальный ENet-кооператив — итоги прогонов

Все прогоны — 27.12.2026, Godot 4.3.stable, копия exe
`%TEMP%\g43copy\Godot_v4.3-stable_win64_console.exe` (для GUI — `...win64.exe`).
Рабочая копия: `planet-colony`, HEAD `a29f49b` (не коммитилось).

## 1. Headless two-process ENet — PASS (обязательный)

Команда (из корня проекта):

```powershell
$godot = "$env:TEMP\g43copy\Godot_v4.3-stable_win64_console.exe"
& $godot --headless --path . --script res://tools/mp_two_process.gd -- --port=7777 --out="$env:TEMP\pc_net_final"
```

Оркестратор сам запускает два процесса:

```
host:   godot --headless --path . --log-file <out>\host.log   -- --mp-host --mp-test --mp-port=7777 --mp-seed=20261225
client: godot --headless --path . --log-file <out>\client.log -- --mp-join=127.0.0.1 --mp-test --mp-port=7777 --mp-seed=20261225
```

Результат: `RUN_TESTS`-независимый смоук — **exit 0**, `MP_SMOKE RESULT: PASS`,
**58/58 проверок**, 11.7 c, оба процесса `MP_EXIT ok=true` (exit 0).
Логи (вне репозитория): `%TEMP%\pc_net_final\host.log`, `client.log`, `summary.txt`, `summary.json`.

- Адрес/порт: хост `0.0.0.0:7777` (`ENetMultiplayerPeer.create_server(7777, 3)`), клиент `127.0.0.1:7777`.
- Лобби: 2 игрока; хост `id=1 local_player_id=1`, клиент `id=2 local_player_id=2`;
  оба `ready=true`, ники «Хост» / «Клиент»; late-join отклоняется; оба создали мир
  `seed=20261225`, 7 секторов, 3 колониста.
- Протокол: `NET_HOST port=7777`, `NET_PEER_CONNECTED`, `NET_HELLO`, `NET_START seed=20261225 players=2`,
  `NET_CLIENT_READY peer=… player=2`, `NET_CMD_ACCEPTED`, `NET_CMD_IMPORT`, `NET_CMD_APPLIED`, `NET_SYNC`.

### state_hash (9 контрольных точек, все совпали)

| tick | host == client | hash |
|---:|---|---:|
| 10 | OK | 754275022 |
| 20 | OK | 21935378 |
| 30 | OK | 254411565 |
| 40 | OK | 2459909382 |
| 50 | OK | 2605224382 |
| 60 | OK | 17751373 |
| 70 | OK | 2293512991 |
| 80 | OK | 3565677798 |
| 90 | OK | 2052642553 |

`last_sync` (оба): `tick=90, ok=true, mismatches=0, last_ok_tick=90, commands_processed=4,
accepted_commands=4, host_hash=client_hash=2052642553`; `late_commands=0`; `sync_history`
одинаковая у обоих (9 записей, все ok); в логах нет `NET_SYNC_MISMATCH` / `SCRIPT ERROR`.

### Команды (4 шт.: 2 хоста + 2 клиента) — дошли, приняты и применены у обоих

| seq | origin | type | accept_tick | execute_tick | tick applied | result |
|---:|---|---|---:|---:|---:|---|
| 1 | host | set_priority | 12 | 16 | 16 | `{"unit_id":1,"value":3,"work_type":"mining"}` ok=true |
| 2 | host | time_control | 12 | 16 | 16 | `{"paused":false,"speed":2}` ok=true |
| 3 | client | set_priority | 18 | 22 | 22 | `{"unit_id":1,"value":2,"work_type":"construction"}` ok=true |
| 4 | client | move | 18 | 22 | 22 | `{"failed":0,"moved":1,"queued":0}` ok=true |

`command_trace` и `accepted_trace` у хоста и клиента идентичны (JSON-сравнение в оркестраторе).
`execute_tick = accept_tick + 4` (COMMAND_DELAY_TICKS=4 > input_delay=2). Команды клиента
(seq 3,4) видны в логе хоста как `origin=client:<peer>`; клиент их не исполнял локально,
а импортировал после `NET_CMD_ACCEPTED` (барьер тиков).

## 2. GUI: два окна на одной машине + скриншоты — PASS

Команды (порт 7780; `--mp-auto` даёт 2.5 с на лобби; `--mp-test` шлёт команды и завершает):

```powershell
$godot = "$env:TEMP\g43copy\Godot_v4.3-stable_win64.exe"
$shots = "C:\Users\Dariu\OneDrive\Documents\deepseek-harness\default-workspace\planet-colony\docs\screenshots"
& $godot --path . --log-file "$env:TEMP\pc_gui_net_final\gui_host.log" -- --mp-host --mp-test --mp-auto --mp-port=7780 --mp-shots=$shots
& $godot --path . --log-file "$env:TEMP\pc_gui_net_final\gui_client.log" -- --mp-join=127.0.0.1 --mp-test --mp-port=7780 --mp-shots=$shots
```

(вторую команду — после появления `NET_HOST` в логе хоста). Результат: оба процесса
`MP_EXIT ok=true`, exit 0; `NET_SYNC role=host tick=90 host_hash=1389169844 client_hash=1389169844 ok=true`;
`NET_SYNC_MISMATCH`/`SCRIPT ERROR` нет. Логи: `%TEMP%\pc_gui_net_final\gui_host.log`, `gui_client.log`.

Скриншоты (1280×720, в репозитории):
- `docs/screenshots/network_host.png` — лобби хоста: 2 игрока, «Готов ✓», «Начать игру», статус сети;
- `docs/screenshots/network_client_lobby.png` — лобби клиента: «Клиент — вы», «Ожидание хоста…», без кнопки старта;
- `docs/screenshots/network_synced.png` — игра у хоста, Label справа сверху: «Сеть: ХОСТ · тик 62 · сверка OK @60 · команд 4 · hash 17751373»;
- `docs/screenshots/network_synced_client.png` — то же окно клиента (доп.).

Важно: для сетевой партии на одном ПК сняли «мир стоит без фокуса окна» в
`GameScreen`/`GlobalMapScreen` (только когда `NetRef.network_game_active()`), иначе
неактивное окно хоста/клиента останавливало тик. В сингле поведение прежнее.

## 3. Тесты

```powershell
& $godot --headless --path . --script res://tests/run_tests.gd
# лог: %TEMP%\pc_run_tests_net3.log — exit 0, «ВСЕ ТЕСТЫ ПРОЙДЕНЫ»
```

- **148 наборов, 3527 проверок, 0 провалов, 0 SCRIPT ERROR** (было 143/3412; добавлено
  5 наборов / 115 проверок в `tests/test_network_local.gd`).
- Новые сьюты: Command round-trip (14), CommandQueue.import_remote (25), LobbyState snapshot (31),
  неактивный Net (22), мини-lockstep на границе тика (23; state_hash совпал на каждом тике 1..40).
- ENet в два процесса проверяется отдельным смоуком `tools/mp_two_process.gd` (см. §1).

## 4. Ограничения (честно)

- **Shared-colony co-op**: оба играют за одного игрока `player_id=1`; отдельных колоний/фракций нет.
- Нет реконнекта, миграции хоста, late-join в идущую партию, ресинка состояния при рассинхроне
  (только WARN/`mismatches`/`NET_SYNC_MISMATCH`).
- Нет предсказания ввода: задержка ~доставка до хоста + 4 тика.
- `TIME_CONTROL`: `set_speed` проверен; pause/unpause в сети не тестировались (путь
  `_drain_time_commands` исполняет TIME_CONTROL до execute_tick) — может разойтись, не используйте паузу в сети.
- Проверено на 2 процессах; код рассчитан на 2–4 игроков (id 2..4), 3–4 клиента вживую не гонялись.
- Сохранение/загрузка сетевой партии между процессами не синхронизируется.
- Клиентские команды: whitelist типов + принудительный `player=1`; античит не входил в задачу.
