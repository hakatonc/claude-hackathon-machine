# Внешние инструменты (проверено на GitHub 26.11.2026)

Все бесплатные (или с бесплатным тарифом) и без риска бана. MCP-сервер = инструмент, который агент вызывает сам.
⚠️ Каждый подключённый MCP добавляет описания своих инструментов в контекст Claude — подключать **по проекту и только нужные**.

## 🎨 Дизайн
| Инструмент | ⭐ | Что даёт | Как подключить | Бесплатно |
|---|---|---|---|---|
| **Google Stitch + stitch-skills** (google-labs-code) | 13k | ИИ-дизайн экранов от Google: генерация UI по тексту/скриншоту, экспорт HTML/кода и **DESIGN.md**; агент работает со Stitch через MCP | `stitch-skills` (скиллы) + Stitch MCP (официальный адрес Google), вход Google-аккаунтом | да (лимит генераций в месяц у Google Labs) |
| **Penpot + penpot-mcp** (официальный) | 0.5k (Penpot 40k+) | Открытый аналог Figma; агент **читает и правит живой холст** через плагин-мост — видишь изменения в реальном времени | аккаунт на penpot.app → Integrations → MCP; плагин в файле | да, open-source |
| design-extract (Manavarya09) | 5.2k | Вытаскивает дизайн-систему любого сайта в токены (DTCG) → основа для DESIGN.md | `npx` CLI / MCP | да |
| awesome-design-md (VoltAgent) | 129k | Готовые DESIGN.md известных брендов — взять стиль за основу | скачано в references | да |
| google design.md CLI | 29k | Линтер DESIGN.md (контраст WCAG, ссылки, порядок) | `npx -p @google/design.md designmd lint` | да |
| screenshot-to-code (abi) | 81k | Скриншот → HTML/Tailwind/React | локально, нужен ключ vision-модели (можно Gemini через OmniRoute) | да |
| openpencil / doop | 7.3k / 2.3k | Холсты, где люди и ИИ-агенты рисуют вместе | десктоп/веб | да, но молодые |
| excalidraw-mcp (официальный) | 5.7k | Схемы/вайрфреймы, которые агент рисует сам | MCP | да |

## 🖥️ Фронтенд
| Инструмент | ⭐ | Что даёт | Как подключить |
|---|---|---|---|
| **Playwright MCP** (Microsoft) | 40k | Агент открывает сайт в браузере, кликает, проверяет — e2e-тесты и проверка вёрстки | `npx @playwright/mcp@latest` |
| **Chrome DevTools MCP** (Google) | 59k | Консоль, сеть, производительность страницы — отладка фронта агентом | `npx chrome-devtools-mcp@latest` |
| **Context7** (Upstash) | 65k | Свежая документация любых библиотек (React, Next, Tailwind…) — меньше выдумок | MCP (`npx @upstash/context7-mcp`) |
| shadcn-ui MCP | 3.1k | Компоненты shadcn/ui с правильной установкой | MCP |
| 21st-dev magic-mcp | 6.7k | 10 000+ готовых React/Tailwind-компонентов | MCP (нужен бесплатный ключ 21st.dev) |
| Lighthouse MCP | 0.2k | Аудит скорости/доступности | MCP |

## ⚙️ Бэкенд
| Инструмент | ⭐ | Что даёт | Как подключить |
|---|---|---|---|
| **PocketBase** | 62k | Готовый бэкенд **одним файлом**: БД, авторизация, файлы, realtime, админка — идеально для хакатона | скачать .exe, запустить |
| **Supabase MCP** (официальный) | 3k | Postgres + авторизация + хранилище в облаке; агент создаёт таблицы сам | бесплатный проект supabase + MCP |
| **dbhub** (Bytebase) | 4k | Экономный по токенам MCP для Postgres/MySQL/SQLite | MCP |
| fastapi_mcp | 12k | Превращает эндпоинты FastAPI в инструменты для агентов | pip |
| Semgrep MCP | 0.7k | Поиск уязвимостей в коде | MCP |
| drawdb | 40k | Рисовать схему БД и получать SQL | веб |

## 🚀 Старт проекта
| Шаблон | ⭐ | Стек |
|---|---|---|
| **wasp-lang/open-saas** | 16k | React + Node + Prisma, вход Google/GitHub, письма, оплата, админка, лендинг — скачано |
| Code42Cate/hackathon-starter | 0.1k | Next.js + Hono + shadcn + Prisma + Docker — скачано |

## 🤖 Для Claude (экономия лимитов и безопасность)
| Инструмент | ⭐ | Что даёт | Риски |
|---|---|---|---|
| **context-mode** (mksglu) | 34k | Не пускает длинный вывод команд в контекст Claude: кладёт в локальный поиск, Claude достаёт только нужное | плагин, локально |
| **codebase-memory-mcp** (DeusData) | 49k | Граф кода: Claude спрашивает «где используется X», а не читает файлы целиком | MCP, локально |
| **agent-usage-guard** (rbartoli) | 0.1k | Сторож лимитов: стоп при 95% окна, не даёт запустить 300 субагентов разом | мод, без сети |
| **ccusage** | 20k | Сколько лимита Claude потрачено по окнам | телеметрия (`DO_NOT_TRACK=1`) |
| **destructive_command_guard** | 6.4k | Блок `rm -rf`, `git reset --hard`, `Remove-Item -Recurse` до запуска | Rust-программа |
| GitHub MCP (официальный) | 35k | Issues/PR/код GitHub из агента | токен GitHub |
| git-mcp (idosal) | 8.5k | Документация любого GitHub-репо для агента — меньше галлюцинаций | удалённый, бесплатный |

## 🗺️ Карта проекта и память между сессиями
| Инструмент | ⭐ | Как строит карту | Для нашего ноутбука | Статус |
|---|---|---|---|---|
| **Graphify** | 153k | tree-sitter (структура кода), **без ИИ-моделей** с `--code-only` / `GRAPHIFY_BACKEND=none`; `graphify query/explain/path`; обновление на коммите | ✅ Python есть, AVX не нужен | встроен в new-project; ставишь: `pip install --user graphifyy` |
| codebase-memory-mcp | 49k | один бинарник на C, граф в SQLite, 17 MCP-инструментов | ⚠️ поиск по смыслу — встроенная нейросеть, может не работать без AVX | запасной |
| code-review-graph | 33k | tree-sitter, SQLite, «минимальный контекст» ~100 токенов | ✅ без `[embeddings]` | альтернатива |
| agentmemory | 31k | память сессий, поиск BM25 без ключей | ⚠️ тяжёлый движок, проверить ОЗУ | позже |
| context-mode | 34k | длинный вывод команд → локальный поиск, в контекст не попадает | ✅ Node 24 есть; ⚠️ запрещает большие Read — может мешать | по желанию |
| serena | 32k | LSP-редактирование по символам | ❌ не карта, тяжело на 8 ГБ | нет |
Правило «3 слоя» (карта → заметки → сырой код) — в `template/CLAUDE.md`.

## 🧪 Тестирование
| Инструмент | ⭐ | Что даёт | Как у нас |
|---|---|---|---|
| **Фильтр качества тестов** (наш, по goldbergyoni + agentic-playwright) | — | ловит `.only/.skip`, `expect(true)`, тесты без проверок | `run-task.ps1` 5б, проверено |
| **Stryker** | 3.4k | мутационное тестирование: «упадут ли тесты, если сломать код» | `mutation` в config (выкл., только critical) |
| **fast-check / Hypothesis** | 5.3k / 9.2k | тесты-свойства для чистых функций | роль `qa-property`, правила в AGENTS.md |
| **Pact** | 1.8k | контракт фронт↔бэк | роль `qa-contract-pact` |
| **Schemathesis** | — | фаззинг API по OpenAPI | роль `qa-api-fuzz` |
| tdd-guard / Probity | 2.4k | хуки «нет кода без красного теста» для Claude | идея уже в паре tests→implement |
| javascript-testing-best-practices | 25k | 50+ правил тестирования | 9 правил в AGENTS.md |
| qodo-cover | 5.7k | ИИ-генерация тестов под покрытие | ❌ заброшен (2025), взята только логика |

## 💻 Программы на ноутбуке (проверено 26.11.2026)
Обозначения: ✅ уже стоит · ⬇ ставит `scripts/install-dev-tools.ps1` · ⬇+ ставит тот же скрипт с `-All` · 🌐 запускается через `npx`, ставить не надо · 👤 нужен только аккаунт (сайт) · ❌ не ставим.

Ограничения ноутбука: 8 ГБ ОЗУ (после загрузки свободно ~1,9 ГБ), нет AVX, WSL не установлен.

| Группа | Инструмент | Статус | Зачем / почему нет |
|---|---|---|---|
| **Git и GitHub** | Git 2.56 | ✅ | версии кода; noreply-почта настроена |
| | GitHub CLI (`gh`) | ⬇ | создать репозиторий, PR, релиз, секреты одной командой; после установки `gh auth login` |
| | GitHub Actions | 👤 | облачная сборка/тесты/Docker-образы — вместо Docker на ноутбуке |
| | Gitleaks | ⬇ | перед публикацией проверить, что ключи не попали в git |
| **Языки и пакеты** | Node 24 + npm 11 | ✅ | фронт и бэк на JS/TS |
| | pnpm | ⬇ | быстрее npm, меньше места на диске |
| | Python 3.14 + pip | ✅ | бэкенд/ИИ-скрипты |
| | uv | ⬇ | Python-проект с зависимостями за секунды (FastAPI) |
| | Go 1.27 | ✅ | быстрый бэкенд одним файлом |
| | .NET | ✅ | есть, на хакатоне вряд ли |
| | Java | ✅ (внутри Android Studio) | для Android-задач |
| | Bun / Deno | ❌ | Node хватает; лишний рантайм = лишние ошибки у исполнителей |
| **Базы данных** | SQLite (`node:sqlite`, встроен в Node 24) | ✅ | локальная БД без установки — по умолчанию для MVP |
| | PocketBase | ⬇ | БД + вход + файлы + realtime + админка одним .exe |
| | Supabase (Postgres в облаке) | 👤 + 🌐 `npx supabase` | облачная БД, вход, хранилище; CLI как зависимость проекта. Локальный Supabase требует Docker — не используем, берём облачный проект |
| | Firebase | ✅ (`firebase-tools`) | если задача про мобильное/realtime |
| | DB Browser for SQLite | ⬇+ | посмотреть базу глазами |
| | PostgreSQL / MySQL / Redis / MongoDB локально | ❌ | съедят ОЗУ; если нужен Postgres — облачный Supabase/Neon, кэш — в памяти процесса |
| **API** | OpenAPI + Prism mock + openapi-typescript | 🌐 | уже в каркасе: контракт → типы → заглушка на порту 4010 |
| | curl | ✅ | проверка API в скриптах |
| | jq | ⬇ | разбор JSON-ответов |
| | Bruno | ⬇+ | ручная проверка API (как Postman, но без облака) |
| **Деплой и показ** | cloudflared | ⬇ | ссылка на демо для жюри (`untun` через npx — запасной) |
| | Cloudflare (Workers со статикой) | 👤 + 🌐 `npx wrangler deploy` | фронт в интернет за минуту (Vercel не подошёл: требует телефон) |
| | Render | 👤 | бэкенд/Docker-образ в облаке бесплатно (собирает сам из Dockerfile) |
| | Netlify / Railway / Fly.io | ❌ | дублируют Cloudflare/Render; у Railway/Fly нет постоянного бесплатного тарифа |
| **Контейнеры** | Docker Desktop | ❌ (пока) | нужен WSL2 + 2–4 ГБ ОЗУ — на 8 ГБ всё начнёт тормозить. **Dockerfile пишем**, собирает GitHub Actions/Render. Поставим после покупки второй планки ОЗУ |
| | Podman Desktop | ❌ | тот же WSL2-движок, выигрыш маленький |
| | Kubernetes (kubectl, minikube, kind, helm) | ❌ | для MVP за сутки не нужен, жюри его не оценит; minikube на 8 ГБ не поднимется. Если задача прямо про k8s — пишем манифесты, проверяем `kubectl --dry-run` (kubectl можно поставить: `Kubernetes.kubectl`, 50 МБ) |
| **Дизайн** | Google Stitch, Penpot | 👤 (подключены через MCP) | экраны и DESIGN.md |
| | Figma | 👤 веб | если организаторы дают макет в Figma |
| | Excalidraw, drawdb | 👤 веб | схемы и схема БД |
| **Фронтенд** | Vite, React/Next, Tailwind, shadcn/ui, lucide | 🌐 | ставятся в проект через npm, глобально не нужны |
| | Playwright MCP 0.0.86, Context7 MCP 4.8.0 | ✅ (npm -g) | глобально, а не через npx: через npx старт 26–33 с → таймаут MCP (репетиция 26.11). Playwright берёт установленный Chrome |
| | Chrome | ✅ | проверка вёрстки, DevTools |
| **Качество** | ESLint/Prettier/Biome, TypeScript, Vitest | 🌐 | в проекте через npm |
| | ripgrep | ⬇ | быстрый поиск по коду |
| | fd, 7-Zip | ⬇+ | удобства |
| **Не ставим** | Visual Studio Build Tools (6+ ГБ), Rust | ❌ | берём пакеты без компиляции (`node:sqlite` вместо better-sqlite3, `bcryptjs` вместо bcrypt) |
| | Облачные CLI (aws, az, gcloud), Terraform | ❌ | хакатонному MVP не нужны, требуют карту |
| | Postman, OBS | ❌ | Bruno легче; запись экрана — встроенная `Win + Shift + R` |

**Порядок подготовки:** 1) запустить `install-dev-tools.ps1` → 2) `gh auth login` → 3) создать аккаунты Supabase, Render (вход через GitHub) и Cloudflare (`npx wrangler login`) → 4) Claude проверяет `gh auth status`, `cloudflared --version`, `pocketbase --version`.

## Рекомендуемый минимум на хакатон
- **Дизайн:** Google Stitch (быстрые экраны + DESIGN.md) или Penpot (живой холст), + design.md lint.
- **Фронт:** Playwright MCP + Context7.
- **Бэк:** PocketBase (если стек свободный) или Supabase MCP.
- **Claude:** context-mode + agent-usage-guard + ccusage.
