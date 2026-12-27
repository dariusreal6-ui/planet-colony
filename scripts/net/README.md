# scripts/net — ENet-кооператив (этап 7)

Настоящая сетевая игра на 2–4 игроков: **хост = ENet-сервер**, клиенты подключаются по
адресу. Реализовано в `net_manager.gd` (автозагрузка `Net` в `project.godot`).

## Модель

**Shared-colony co-op.** Оба игрока управляют одной колонией: в партии все команды
исполняются с `player_id = 1` (UI и так использует player 1). В лобби видны 2 разных
игрока (хост id=1, клиенты id=2..4), но владение в мире общее. Отдельных фракций/колоний
на игрока нет — это осознанное упрощение.

## Поток

1. `Net.host_game(port, nickname, faction)` → `ENetMultiplayerPeer.create_server(port, 3)`
   (порт по умолчанию **7777**, максимум 4 игрока всего = хост + 3 клиента).
   `Net.join_game(address, port, ...)` → `create_client` (по умолчанию `127.0.0.1:7777`).
2. Хост авторитетен для лобби (`LobbyState`): при `peer_connected` добавляет игрока,
   клиент шлёт `_rpc_hello` (ник/фракция/версия протокола), хост отвечает `welcome`
   (id клиента) и снапшотом `LobbyState.to_dict()`. Готовность/фракция клиента идут
   запросами хосту; клиент видит только зеркало (`LobbyState.from_dict`).
3. Хост жмёт «Начать игру» → `Net.start_game(seed, gen_settings)` рассылает
   `_rpc_start_game` c seed, `WorldGenSettings.to_dict()`, снапшотом лобби, версией
   протокола. Оба создают **одинаковый** `GameSession.new(seed, data, [], gen, null)`
   (пустые слоты — как одиночная партия; мастер колонистов для coop пропущен).
4. Команды. `CommandProcessor.enqueue()` перехватывает их в сетевой партии
   (`Net.intercept_enqueue`):
   - клиент **не** исполняет свою команду локально — шлёт `_rpc_command_request` хосту;
   - хост принудительно ставит `player = 1`, назначает `seq = world.next_command_seq`,
     `issued_tick = world.tick`, `execute_tick = accept_tick + COMMAND_DELAY_TICKS` (=4,
     больше `input_delay = 2`), кладёт в свою `CommandQueue` и рассылает
     `_rpc_command_accepted` всем клиентам;
   - клиент складывает принятые команды в staging и импортирует их в
     `CommandQueue.import_remote()` (без пересчёта seq/тиков) на границе
     `accept_tick → accept_tick+1`, синхронно с хостом. `world.next_command_seq`
     подтягивается до `seq+1`.
   - вне сети (сингл, тесты, лобби) `enqueue` идёт прежним путём `LocalTransport`.
5. **Барьер тиков.** Хост после каждого тика шлёт `_rpc_tick_done(tick)`; клиент шагает
   тик T только когда `host_tick >= T`. Надёжный упорядоченный ENet-канал гарантирует:
   команда, принятая хостом на тике T, приходит клиенту до `tick_done(T+1)` и попадает
   в очередь на той же границе, что и у хоста. Поэтому `world.command_queue` и
   `next_command_seq` (входят в `state_hash`) совпадают на каждом тике.
   Хост перед стартом ждёт `_rpc_client_ready` (клиент шлёт его после создания мира;
   таймаут 6 с). `Simulation.step()` вызывает хуки `Net.can_advance / before_local_tick /
   after_local_tick`.
6. **Сверка.** На каждом hash-тике (`tick % hash_interval == 0`, каждые 10 тиков)
   `Simulation._maybe_hash()` → `Net.notify_local_hash()`:
   хост рассылает `{tick, hash}`, клиент сравнивает со своим `world.state_hash()` и шлёт
   `_rpc_hash_report`. Результат:
   - `Net.last_sync = {tick, host_hash, client_hash, ok, mismatches, last_ok_tick, commands_processed, ...}` у обоих;
   - `Net.sync_history` — история сверок (одинаковая у хоста и клиента);
   - строки `NET_SYNC ...` в логе; при расхождении `NET_SYNC_MISMATCH`, `mismatches++`.
   Ресинка состояния при рассинхроне нет (см. ограничения). Сверка ловит расхождение,
   но не чинит его.
7. Применённые команды: `Net.command_trace` (seq, type, тик исполнения, ok, result) —
   одинаковый у обоих при синхронной игре. `Simulation` зовёт `Net.notify_command_executed`.

## Файлы

- `net_manager.gd` — автозагрузка `Net`: ENet, лобби, RPC, команды, барьер, сверка, `last_sync`.
- `lobby_state.gd`, `lobby_player.gd` — модель лобби + `to_dict/from_dict`.
- `local_transport.gd`, `network_transport.gd` — прежний локальный транспорт (сингл/тесты).
- `scripts/commands/command_queue.gd` — `import_remote()` (без пересчёта тиков/seq).
- `scripts/commands/command_processor.gd` — хук `enqueue()` → `Net.intercept_enqueue`.
- `scripts/tick/simulation.gd` — хуки барьера/импорта/хеша/применённых команд.
- `scripts/main.gd` — обработчики Net, CLI `--mp-*`, two-process драйвер, сетевой индикатор.
- `scripts/ui/coop_screen.gd` — поля ник/адрес/порт, кнопки хост/подключиться, статус/ошибки.
- `scripts/ui/lobby_screen.gd` — сетевой режим: зеркало лобби, «Ожидание хоста…», ready/faction запросами.
- `tests/test_network_local.gd` — юнит/интеграционные тесты без сокета (в `run_tests.gd`).
- `tools/mp_two_process.gd` — **реальный двухпроцессный ENet-смоук** с проверками.

## Запуск

Из корня проекта, Godot 4.3:

```powershell
# Двухпроцессный ENet-смоук (хост + клиент, headless, логи вне репозитория):
& $godot --headless --path . --script res://tools/mp_two_process.gd -- --port=7777 --out="$env:TEMP\pc_net"
# → summary.json / summary.txt / host.log / client.log; exit code 0/1.

# Вручную два процесса (логи вне репо):
& $godot --headless --path . --log-file "$env:TEMP\host.log" -- --mp-host --mp-port=7777
& $godot --headless --path . --log-file "$env:TEMP\client.log" -- --mp-join=127.0.0.1 --mp-port=7777
# --mp-test: автостарт при 2 готовых, команды с обоих, MP_RESULT {...}, выход 0/1.
# --mp-auto: автостарт через 2 с (без тестовых команд, для GUI-демо).

# GUI: два окна (на одной машине окна не обязаны быть в фокусе — в сетевой партии тик идёт):
& $godot --path . -- --mp-host --mp-auto --mp-port=7777 --mp-shots=docs/screenshots
& $godot --path . -- --mp-join=127.0.0.1 --mp-port=7777

# Юнит-тесты сети + полный прогон:
& $godot --headless --path . --script res://tests/run_tests.gd
```

В обычном GUI: «Кооператив» → «Создать лобби» (хост) / адрес `127.0.0.1`, порт `7777`,
«Подключиться» (клиент) → лобби → хост «Начать игру» → оба в игре; маленький Label
справа сверху показывает роль, тик, последнюю сверку, число команд и hash.

## Ограничения

- **Shared-colony**: оба играют за `player_id = 1`; отдельных колоний/фракций/владельцев
  юнитов нет, `not_owner`-проверки для второго игрока не задействованы.
- **Нет реконнекта, миграции хоста, late-join** в идущую партию (подключение после старта
  отклоняется). При обрыве соединения партия завершается; у клиента тик замирает.
- **Нет ресинка состояния**: при рассинхроне только WARN/`mismatches`/`NET_SYNC_MISMATCH`;
  мир не пересылается. Причина рассинхрона (если случится) — недетерминизм симуляции,
  а не сетевой слой.
- **Нет предсказания ввода**: задержка применения команды = время доставки до хоста +
  `COMMAND_DELAY_TICKS` (4 тика) + ожидание тика; локальный отклик ~0.4–0.8 с.
- **TIME_CONTROL**: смена скорости (`set_speed`) проверена в двухпроцессном прогоне;
  пауза/снятие паузы в сетевой партии НЕ тестировались. На паузе `Simulation._drain_time_commands`
  исполняет TIME_CONTROL-команды, не дожидаясь `execute_tick`, поэтому pause/unpause может
  разойтись по тикам между хостом и клиентом — для сетевых партий паузу лучше не использовать.
- **Тестировано на 2 процессах** (хост + 1 клиент, порт 7777). Код рассчитан на 2–4 игроков
  (лобби, id 2..4, `create_server(port, 3)`), но 3–4 клиента вживую не прогонялись.
- **Скриншоты GUI**: `docs/screenshots/network_host.png`, `network_client_lobby.png`,
  `network_synced.png` (+ `network_synced_client.png`) сняты прогоном
  `--mp-host --mp-test --mp-auto --mp-shots=docs/screenshots` (порт 7780) и
  `--mp-join=127.0.0.1 --mp-test --mp-shots=docs/screenshots`; оба процесса вышли с кодом 0.
  Для сетевой партии на одном ПК снято ограничение «мир стоит без фокуса окна» в
  `GameScreen`/`GlobalMapScreen` (иначе второй оконный процесс вставал бы).
- **Хост ждёт готовности клиента** до 6 с после старта (иначе таймаут и старт без него).
- **Сохранение/загрузка** сетевой партии не синхронизируются между процессами
  (сохранение — локальное действие, в сетевом режиме не тестировалось).
- **Доверие**: хост проверяет только whitelist типов команд и принудительно ставит
  `player=1`; содержимое `params` валидирует обычный `CommandProcessor` (как в сингле).
  Античит/защита от злонамеренного клиента не входили в задачу.
- **ENet/IPv4**; NAT/публичные серверы/ретрансляция не рассматривались (localhost/LAN).
- **GUI-проверка** — вспомогательная (скриншоты); обязательная проверка синхронизации —
  headless two-process смоук.
