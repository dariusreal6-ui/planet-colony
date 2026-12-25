# CHANGELOG — Planet Colony

Версии — это git-теги на `main`. Откатиться на любую версию можно в любой момент.

## v0.2.0 — этап 2 (черновик / точка отката)

Колонисты, навыки, колонии, стадии, плодородие. Тесты этапа 1 зелёные.

- **Данные**: `colony.json` (стадии, основание, плодородие, рост), `colonists.json`,
  `skills.json`, `buildings.json`, секция `start` в `config.json`.
- **Ядро**: `Colony`, `Building`, `WorkTask`; навыки и приказы в `Unit`;
  колонии/задачи/постройки в `WorldState`; `spawn_colonist()`.
- **Системы**: `GatherSystem`, `ConstructionSystem` (construct/upgrade/found),
  `ColonySystem` (плодородие `F_{t+1} = F_t + g(1 − F_t/F_max) − d·H_t`, рост населения).
  Порядок тика: ресурсы → движение → добыча → бой → стройка → колонии.
- **Команды**: `GATHER`, `PATROL`, `BUILD`, `FOUND_COLONY`, `UPGRADE_COLONY`.
- **Не доделано**: стартовая колония и колонисты в `GameBootstrap`, цикл патруля,
  тесты этапа 2.

## v0.1.0 — этап 1

Ядро без графики и сети: генерация планеты по seed, ресурсы и их восстановление,
A* на 4/8 соседях, тик-цикл (10/с) и часы, слой команд `MOVE`/`STOP`, детерминизм,
пресеты экспорта и CI.

---

## Как откатиться

```bash
# посмотреть версии
git tag -l

# посмотреть, что в версии
git show v0.1.0 --stat

# временно переключиться на версию (detached HEAD — только посмотреть/запустить)
git checkout v0.1.0

# вернуть основную ветку к версии (осторожно: переписывает main)
git checkout main
git reset --hard v0.1.0
git push --force-with-lease origin main

# безопаснее — новая ветка от версии
git checkout -b rollback/v0.1.0 v0.1.0
```

## Как выпускать следующую версию

```bash
git commit -am "feat: ..."
git tag -a v0.3.0 -m "этап 3: бой и туман войны"
git push origin main --follow-tags
```
