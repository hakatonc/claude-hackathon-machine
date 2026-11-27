# Исследование GitHub (26.11.2026)

35 поисковых направлений по всем частям проекта, ~200 репозиториев в выдаче, 16 изучены по коду/README.
Правило отбора: польза для нашей схемы, свежесть, звёзды как сигнал (не гарантия), **никакого риска бана**.

## ✅ Уже внедрено (и проверено)
| Идея | Откуда | ⭐ | Где у нас |
|---|---|---|---|
| Переводчик в обычном окне Claude Code (запрос → EN до попадания в контекст, ответ → RU на экране) | jzx05/cc-translate | — | установлен, переводит Gemini Lite через OmniRoute |
| Детерминированный фильтр до ИИ-ревью: секреты, заглушки, чужие пути, размер диффа | alibaba/open-code-review | 56k | `run-task.ps1` шаг 5б → `gate_failed` |
| 4 принципа для ИИ-кодеров: думать до кода, проще, хирургично, через проверку | multica-ai/andrej-karpathy-skills | 235k | `template/AGENTS.md` |
| Короткие ответы: «ответ первым», без церемоний, код/пути дословно | JuliusBrussee/caveman | 122k | `AGENTS.md`, `template/CLAUDE.md` |
| «Правь, не переписывай файл целиком» | abi/screenshot-to-code | 81k | `AGENTS.md` |
| Сценарии приёмки КОГДА → ТОГДА | Fission-AI/OpenSpec | 75k | `tasks/_TEMPLATE.md` |
| DESIGN.md — формат дизайн-системы для агентов + линтер (контраст WCAG, порядок разделов) | google-labs-code/design.md | 29k | `design-lead`: первая задача → DESIGN.md + `designmd lint` |
| План переживает `/clear`, «3 одинаковые ошибки → смени подход» | OthmanAdi/planning-with-files | 28k | `template/CLAUDE.md` (docs/PLAN.md) |
| Ревьюер другого производителя | omnigent-ai/omnigent | 11k | перекрёстное ревью |
| Канбан, задача = агент + ветка | OrchestratorInc/agent-orchestrator | 15k | `status.ps1` |
| Маршруты по типу задачи | musistudio/claude-code-router | 38k | tiers |
| Цикл проверка → исправление | Yeachan-Heo/oh-my-claudecode | 41k | автоповышение |
| Роли передают документы | FoundationAgents/MetaGPT | 71k | MVP → контракты → ТЗ |
| Исполнитель спрашивает, а не выдумывает | OpenBMB/ChatDev | 35k | «Вопросы/противоречия» |
| Застой и зацикливание | liuchunwei732-cmyk/loopbuster | 0.1k | пожарные |

## 🧰 Кандидаты на этап «инструменты» (нужно твоё решение)
| Инструмент | ⭐ | Зачем нам | Риски |
|---|---|---|---|
| **rbartoli/agent-usage-guard** (мод Claude Code) | 0.1k | Сторож лимитов Claude: не даёт разом запустить много субагентов, спрашивает при 80% окна, запрещает при 95%, рвёт повтор одной и той же падающей команды. Без сети | молодой проект; только для агентов Claude |
| **ccusage/ccusage** | 20k | `npx ccusage@latest blocks` — смотреть расход Claude по 5-часовым окнам | телеметрия раз в день (`DO_NOT_TRACK=1`) |
| **Dicklesworthstone/destructive_command_guard** | 6.4k | Хук, блокирующий `rm -rf`, `git reset --hard`, `Remove-Item -Recurse`, `format`… — защита от бесплатных исполнителей с доступом к командам | программа на Rust (ставишь сам), есть Windows-установщик |
| **wasp-lang/open-saas** | 16k | Бесплатный SaaS-шаблон: React + Node + Prisma, вход Google/GitHub, письма, оплата — старт хакатона за минуты | большой стек |
| **Code42Cate/hackathon-starter** | 0.1k | Next.js + Hono + shadcn + Prisma + Docker — лёгкий хакатонный каркас | мало звёзд |
| **abi/screenshot-to-code** | 81k | Скриншот → HTML/Tailwind/React — для дизайн-отдела | нужен ключ модели с vision |
| **VoltAgent/awesome-design-md** | 129k | Готовые DESIGN.md известных брендов — взять за основу стиля | — |
| **VoltAgent/awesome-claude-code-subagents** | 27k | 100+ промптов субагентов — улучшить наших руководителей отделов | общие пороги, не под нас |

## 🆓 Новые бесплатные провайдеры (из mnfst/awesome-free-llm-apis, 14k ⭐)
| Провайдер | Лимит | Что нужно | Вывод |
|---|---|---|---|
| **AxForge** | 3 млн токенов / 30 дней | регистрация; с 27.11.2026 токены только после проверки карты | ❌ убран |
| Runcrate | недельная квота | вход GitHub, аккаунт старше 30 дней | ✅ если GitHub-аккаунту > 30 дней |
| Aion Labs | 20 тыс. токенов/день | регистрация | слабо, по желанию |
| Gonka Broker | ~1 млн токенов/мес | SMS (не VoIP) | возможно, нужен номер |
| Kilo Gateway, OVH anonymous, LLM7 | без ключа | — | не работают через OmniRoute (проверено) |
| ModelScope, SiliconFlow | — | паспорт КНР | ❌ |

## ❌ Отвергнуто
| Что | Почему |
|---|---|
| decolua/9router и подобные «бесплатные Claude/GPT» | чужие подписки/OAuth — риск бана |
| caveman Cloud «Auto» | отправляет запросы и CLAUDE.md во внешнее облако; телеметрия по умолчанию |
| microsoft/LLMLingua, leanctx (сжатие промптов) | Python + свои модели — тяжело для 8 ГБ |
| ruvnet/ruflo, HKUDS/DeepCode, emdash, agentbox | тяжёлые платформы, дублируют наш конвейер |
| claude-code-router как основной шлюз | дублирует OmniRoute; вход по подписке через прокси нельзя |

## Как искать дальше (правило)
В каждом запросе: 5–10 формулировок через GitHub API + WebSearch, смотреть звёзды и дату, **читать код** перед советом.

## Дыры процесса и готовые решения (26.11.2026, после разбора пути «MVP → прототип»)
| # | Дыра | Решение в наборе | Источник |
|---|---|---|---|
| 1 | Субагенту дизайна недоступен Stitch (MCP у самописных агентов часто не грузится) | Stitch вызывает тимлид или general-purpose с текстом design-lead | anthropics/claude-code#34935 |
| 2 | Никто не смотрит на страницу глазами | агент `design-review` (Playwright: 1440/768/375, клавиатура, контраст, состояния) | OneRedOak/claude-code-workflows |
| 3 | Конфликты в общих файлах | `check-tasks.ps1`: пересечения allowed в одной волне = ошибка; общие файлы — каркас/интеграторы | ruah-dev/ruah-orch |
| 4 | Фронт и бэк по-разному понимают контракт | `docs/openapi.yaml` → `openapi-typescript` (типы) + `prism mock` (заглушка) | openapi-ts/openapi-typescript, stoplightio/prism, mrtnvh/openapi-monorepo-demo |
| 5 | Исполнитель подгоняет тесты под свой код | приёмочные тесты тимлида `tests/acceptance/` до исполнителей, защищены (`protectedPaths`) | swingerman/atdd (engineer) |
| 6 | Нет показа жюри | `demo-tunnel.ps1` (быстрый туннель Cloudflare, без аккаунта) — запускает человек | unjs/untun, Cloudflare Quick Tunnels |
| 7 | Нет плана по времени | раздел «Время» в docs/PLAN.md: 50% — сквозное демо, Т−3 ч заморозка | — |
| 8 | Пустой сайт на показе | демо-данные `npm run seed` в каркасе | — |
| 9 | Размытые ТЗ | `check-tasks.ps1` (запрещённые слова, разделы) + проверка ТЗ Sonnet | — |
| 10 | Лимиты в день хакатона | `doctor.ps1 -Ping -Quarantine` утром: молчащие модели сразу в карантин (с повторной попыткой) | — |
Плюс: важные задачи (`critical`) делает и утверждает Claude Sonnet; Codex — только ступень лестницы. EGM (google/elephant-goldfish-model) — проверка архитектуры и сверка документов с кодом.