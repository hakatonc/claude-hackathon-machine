# Claude Hackathon Kit — машина генерации проектов

Claude (тимлид) думает, планирует и проверяет. Код пишут **бесплатные модели** через OmniRoute,
параллельно, каждая в своей ветке git. Claude тратит лимиты только на то, где без него будет плохо.

```
 Человек + Claude          Claude пишет ТЗ        Бесплатные исполнители (параллельно)      Автопроверка          Claude
┌──────────────┐  MVP   ┌─────────────────┐     ┌── T01 (тесты)  ветка task/T01 ──┐     ┌──────────────┐   ┌──────────┐
│ /hack-mvp    │ ─────▶ │ /hack-tasks     │ ──▶ ├── T02 (код)    ветка task/T02 ──┤ ──▶ │ тесты, рамки │──▶│ /hack-run│
│ MVP+контракты│        │ tasks/T*.md     │     └── T03 (код)    ветка task/T03 ──┘     │ файлов, итог │   │ merge /  │
└──────────────┘        └─────────────────┘           run-batch.ps1                     └──────────────┘   │ /hack-fix│
                                                                                                           └──────────┘
                              ▲                    провал → урок в lessons.md → новое ТЗ → (эскалация модели)    │
                              └──────────────────────────────────────────────────────────────────────────────┘
```

## Что внутри

| Папка | Что это |
|---|---|
| `global/` | Ставится в `~/.claude`: команды `/hack-*` и дешёвые субагенты `log-reader`, `reviewer` |
| `template/` | Шаблон проекта: роль тимлида (CLAUDE.md), правила исполнителей, шаблон ТЗ, уроки, настройки |
| `scripts/` | Машина: запуск задач, параллельные волны, проверка, слияние, статус, диагностика |
| `docs/` | Провайдеры OmniRoute, работа вдвоём, экономия лимитов |

## Установка (один раз на ноутбук)

```powershell
git clone https://github.com/hakatonc/claude-hackathon-machine.git claude-hackathon-kit
cd claude-hackathon-kit
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

`install.ps1` копирует команды и субагентов в `~/.claude` (старые файлы сохраняет в `~/.claude/backups/kit-*`).
Роль тимлида включается только в проектах, созданных из шаблона, — другие проекты не затронуты.
Вход в Claude, ключи и история **не трогаются и не попадают в репозиторий**.

Потом:
1. Запустить OmniRoute: `omniroute serve` (панель: `omniroute dashboard`).
2. В панели OmniRoute создать **API-ключ** для исполнителей и добавить бесплатных провайдеров — см. [docs/providers.md](docs/providers.md).
3. Скопировать `.env.example` → `.env.local` и вписать ключ.
4. Проверка: `powershell -File .\scripts\doctor.ps1`

## Работа на хакатоне

```powershell
# 1. Новый проект из шаблона
powershell -File .\scripts\new-project.ps1 -Name my-hack -Path C:\hack
cd C:\hack\my-hack
claude            # открыть тимлида в папке проекта
```

В Claude:
1. `/hack-mvp` — обсуждаем идею, Claude пишет `docs/MVP.md`, архитектуру и **контракты** (типы, API).
2. `/hack-tasks` — Claude режет MVP на задачи `tasks/T*.md` по шаблону.
3. `/hack-run` — Claude запускает волну исполнителей параллельно, читает только короткие итоги,
   сливает успешные ветки, на провалы пишет новые ТЗ (`/hack-fix`) и дописывает уроки.
4. `/hack-ship` — сдача (перед ней проверка `ecc-verification-loop`, после — `/hack-learn`): проверка ключей (`pre-publish.ps1`, Gitleaks), README для жюри, хостинг Cloudflare/Render
   (`docs/deploy.md`), запасное видео, презентация `presentation/slides.html`, финальный чек-лист.

Вручную то же самое:
```powershell
powershell -File C:\path\claude-hackathon-kit\scripts\run-batch.ps1          # все готовые задачи, параллельно
powershell -File C:\path\claude-hackathon-kit\scripts\status.ps1             # таблица статусов
powershell -File C:\path\claude-hackathon-kit\scripts\merge-task.ps1 -Id T02 # слить проверенную задачу
```

## Что машина делает сама (без затрат лимитов Claude)
- **Лестница моделей + автоповышение** (`run-batch -AutoEscalate`): провал → следующая, более сильная бесплатная модель.
- **Бесплатное перекрёстное ревью** (идея из omnigent): после тестов дифф проверяет модель *другого* производителя;
  «ПРАВКИ» → задача уходит на исправление с замечаниями. Настройка — `review` в `machine.config.json`.
- **Канбан-статус** (идея из agent-orchestrator): `status.ps1` показывает Очередь / В работе / Нужен тимлид / К слиянию / Слито.
- **Уроки** (`lessons.md`): каждая ошибка исполнителя становится правилом для всех следующих.
- **Инвентаризация моделей**: `scripts/inventory-models.ps1` проверяет все модели всех провайдеров → `docs/models-inventory.csv`.

## Из ECC (github.com/affaan-m/ECC, MIT) — облегчённо, под этот набор
Ставить ECC целиком не нужно: он рассчитан на то, что весь код пишет Claude, и съедает лимит. Взято только полезное:
- **Хуки проекта** (`template/.claude/settings.json` + `hooks/kit-hooks.js`, один быстрый node-процесс): при старте сессии тимлид видит `docs/PLAN.md` и авто-снимок; снимок обновляется перед сжатием и после ответа; сбойный MCP-сервер — пауза 5 мин.
- **Проверки исполнителя** (`run-task.ps1`, фильтр до ИИ-ревью): `console.log`/`debugger`, пустые `catch {}`; защищены конфиги линтера/тестов/TS, `.claude/**`, `CLAUDE.md`, `AGENTS.md` (идея config-protection). В `AGENTS.md` — самопроверка перед сдачей (verification-loop).
- **Скиллы** `ecc-*`: search-first, api-design, tdd-workflow, e2e-testing, frontend-design-direction, frontend-patterns, backend-patterns, verification-loop, context-budget — встроены в шаги /hack-*.
- **Субагенты**: `build-error-resolver`, `security-reviewer`, `silent-failure-hunter` (Sonnet, только по решению тимлида).
- **Самообучение** `/hack-learn`: уроки проекта и статистика моделей → `~/.claude/hack-instincts.md` с уверенностью; сильные правила предлагаются в набор навсегда.
Не взято: ручной `/compact` (сжатие автоматическое), тяжёлые хуки на каждое действие, 300+ скиллов под чужие языки, облачные сервисы ECC.

## Исполнители (engine в ТЗ)

| engine | Кто пишет код | Стоит лимитов Claude? |
|---|---|---|
| `free` | Claude Code без подписки → OmniRoute → бесплатная модель | **Нет** (режим `--bare`, вход по подписке игнорируется) |
| `free-strong` | то же, но сильная бесплатная модель/комбо | Нет |
| `codex` | Codex CLI (бесплатный тариф ChatGPT или подписка) | Нет |
| `lead` | Claude сам, в своей сессии | Да — только для сложного |

Эскалация при повторных провалах: `free → free-strong → codex → lead`.

## Железо
На 8 ГБ ОЗУ держим **3 исполнителя одновременно** (`maxParallel` в `machine.config.json`).
Больше параллельности — за счёт второго ноутбука напарника: см. [docs/team.md](docs/team.md).
