# Карта бесплатных моделей (проверено 26.11.2026, каждая — настоящим запросом)

Полный сырой список: `docs/models-inventory.csv` (пересоздаётся `scripts/inventory-models.ps1`).
Все источники — с **постоянным** лимитом, официальные ключи, без риска бана.

## Рабочие модели (32)
| Модель (id в OmniRoute) | Провайдер | Скорость | Лимит | Лучше всего для |
|---|---|---|---|---|
| `gemini/gemini-3-flash-preview` | Google | 2 с | сотни/день | основной код, длинный контекст (1M) |
| `gemini/gemini-3.1-flash-lite` | Google | 2 с | больше, чем у Flash | простое, шаблонное |
| `groq/openai/gpt-oss-120b` | Groq | 2 с | 1000/день | быстрый сильный код |
| `groq/openai/gpt-oss-20b` | Groq | 1 с | 1000/день | очень быстро, простое |
| `zai/glm-4.7-flash` | Z.ai | 3–6 с | ~1000/день, 1 параллельно | код, ревью |
| `cf/@cf/qwen/qwen2.5-coder-32b-instruct` | Cloudflare | 4 с | общий: 10k нейронов/день | код. **Не для исполнителя**: вызовы инструментов отдаёт текстом (репетиция 27.11) |
| `cf/@cf/openai/gpt-oss-120b` | Cloudflare | 6 с | общий CF | код, ревью |
| `cf/@cf/openai/gpt-oss-20b` | Cloudflare | 3 с | общий CF | простое |
| `cf/@cf/meta/llama-3.3-70b-instruct-fp8-fast` | Cloudflare | 4 с | общий CF | тексты, простой код |
| `cf/@cf/meta/llama-4-scout-17b-16e-instruct` | Cloudflare | 10 с | общий CF | картинки (vision) |
| `cf/@cf/mistralai/mistral-small-3.1-24b-instruct` | Cloudflare | 4 с | общий CF | тексты |
| `cf/@cf/qwen/qwen3.8-27b` | Cloudflare | 44 с | общий CF | рассуждения (медленно) |
| `cf/@cf/aisingapore/gemma-sea-lion-v4-27b-it`, `cf/@cf/ibm-granite/granite-4.0-h-micro`, `cf/@cf/daily-co/phonellm-mini-alpha-2`, `cf/@cf/mistral/mistral-7b-instruct-v0.2-lora` | Cloudflare | 2–17 с | общий CF | запасные, слабые |
| `cohere/command-a-03-2025`, `cohere/command-a-plus-05-2026` | Cohere | 2–3 с | **1000/месяц на все** | большой контекст, тексты |
| `cohere/command-a-reasoning-08-2025` | Cohere | 4 с | 1000/мес | алгоритмы, логика |
| `cohere/command-a-vision-07-2025`, `cohere/c4ai-aya-vision-32b` | Cohere | 3–4 с | 1000/мес | вёрстка по скриншоту |
| `cohere/command-a-translate-08-2025`, `cohere/c4ai-aya-expanse-32b` | Cohere | 2–5 с | 1000/мес | переводы, мультиязычность |
| `cohere/command-r-plus-08-2024`, `cohere/command-r-08-2024`, `cohere/command-r7b-12-2024` | Cohere | 2–19 с | 1000/мес | запасные |
| `openrouter/nvidia/nemotron-3-ultra-550b-a55b:free` и ещё 7 `:free` | OpenRouter | 1–5 с | **50/день на все** | самое сложное |
| GPT-6.1 (Codex CLI) | OpenAI | ~40 с/задача | квота ChatGPT | сложное, последняя бесплатная ступень |

## Не работают (и почему) — не тратить на них время
- Gemini 2.5 Flash / Flash Lite / Pro, 3.1 Pro, 3.7 Flash — сняты для новых пользователей или нет в бесплатном каталоге.
- Z.ai GLM-4.7 / GLM-5.x — платные (только GLM-4.7-Flash бесплатна).
- Groq Llama 3.3 70B, Llama 4 Scout, Qwen3 — недоступны новому аккаунту (404).
- Cloudflare: Kimi K2.6, QwQ, GLM-5.3, Inkling, Apertus — нет доступа на бесплатном тарифе; модели картинок/речи — не чат.

## Маршруты по типу задачи (engine в ТЗ)
| Тип задачи | engine | Основная → запасная модель |
|---|---|---|
| простое/шаблонное | `free-lite` | Gemini 3.1 Flash Lite → Groq GPT-OSS 120B |
| обычный код | `free` | Gemini 3 Flash → Gemini 3.1 Flash Lite |
| код (другой лимит) | `free-glm` / `free-coder` | GLM-4.7 Flash / Qwen Coder 32B → GPT-OSS 120B (CF) |
| много файлов, большой контекст | `free-long` | Gemini 3 Flash (1M) → Cohere Command A |
| алгоритмы, сложная логика | `free-reason` | Cohere Command A Reasoning → GPT-OSS 120B (CF) |
| вёрстка по скриншоту | `free-vision` | Cohere Command A Vision → Llama 4 Scout (CF) |
| авто-выбор | `free-strong` | `auto/best-coding` (OmniRoute сам) |
| самое сложное из бесплатного | `free-big` | Nemotron 3 Ultra 550B → Cohere Command A |
| последняя бесплатная ступень | `codex` | GPT-6.1 |
| бесплатные не справились | `claude-haiku` → `claude-sonnet` → тимлид | (тратит подписку) |

**Распределение лимитов:** задачи одной волны раскидывать по разным провайдерам (Gemini / Groq / Z.ai / Cloudflare) —
так 4 независимых дневных лимита расходуются параллельно. Cohere и OpenRouter — только для своих спец-задач.
