# OmniRoute: бесплатные провайдеры для исполнителей

OmniRoute — локальный шлюз (`http://127.0.0.1:20128`). Исполнители ходят в него, он — к провайдерам,
и сам переключается на следующего, когда у одного кончилась квота.

## Безопасность (важно)
- OmniRoute запускать **только локально**, наружу порт не открывать.
- Ключи от подписок (Claude, ChatGPT) в OmniRoute **не добавлять** — только бесплатные ключи провайдеров.
- Исполнителям давать отдельный API-ключ OmniRoute (панель → API Keys), он лежит в `.env.local`.
- В код хакатона не попадает ничего секретного: `.env.local` в `.gitignore`.

## Какие провайдеры добавить (аккаунты и ключи создаёшь сам)
Лимиты бесплатных тарифов часто меняются — смотри актуальные в панели OmniRoute и у провайдера.

| Провайдер | Зачем | Где взять ключ |
|---|---|---|
| Google AI Studio (Gemini) | основной: быстрый Flash, сильный Pro | aistudio.google.com → Get API key (**уже подключён**) |
| Cerebras | очень быстрый, крупные открытые модели (Qwen и др.) | cloud.cerebras.ai |
| Groq | быстрые открытые модели, хороши для простых задач | console.groq.com |
| OpenRouter | десятки моделей с пометкой `:free` | openrouter.ai → Keys |
| Mistral | Codestral / Devstral — модели для кода | console.mistral.ai (бесплатный тариф) |
| GitHub Models | бесплатный доступ по аккаунту GitHub | github.com/marketplace/models |

Добавление через командную строку (ключ из переменной окружения, не светится в истории):
```powershell
$env:KEY = '<КЛЮЧ>'; omniroute providers add groq --name groq-hackathon --credential-env KEY --yes; Remove-Item Env:KEY
```
⚠️ **Не используй `omniroute setup --add-provider`**: эта команда молча перезаписывает пароль панели
значением `INITIAL_PASSWORD` из `.env` пакета (по умолчанию — пароль-подсказка со страницы входа).
Или в панели: `omniroute dashboard` → Providers → Add.

## Проверено 26.11.2026 (что реально работает бесплатно)
| Провайдер | Статус | Рабочие модели для кода |
|---|---|---|
| Gemini (AI Studio) | ✅ | `gemini/gemini-3-flash-preview`, `gemini/gemini-3.1-flash-lite` |
| Groq | ✅ | `groq/openai/gpt-oss-120b` (у нового аккаунта часть моделей недоступна) |
| OpenRouter | ✅ ~50 запросов/день | `openrouter/nvidia/nemotron-3-ultra-550b-a55b:free`, `...nemotron-3.5-super-vl:free`, `.../ernie-5.5-flash-preview:free`, `.../ling-3.2-flash:free`, `.../particle-1:free` |
| Маршрут OmniRoute | ✅ | `auto/best-coding`, `auto/best-coding-fast` — сами выбирают из подключённых |
| Cerebras | ❌ нужна карта | — |
| SambaNova | ❌ нужна карта | — |
| HuggingFace | ❌ кредиты исчерпаны | — |
| Mistral | ❌ бесплатного API больше нет | — |
| NVIDIA NIM | ⏸ нужен номер телефона (SMS) | — |
| OpenCode Free, Cloudflare Playground, Felo, UncloseAI и др. без ключа | ❌ закрыты/не работают | — |

Проверка моделей: `powershell -File scripts\test-models.ps1 -Models <id,id>` (каждая проверка тратит 1 запрос лимита).

## Комбо (цепочка с автопереключением)
В панели OmniRoute создай комбо, например `free-coder`:
`Gemini Flash → Cerebras (Qwen) → Groq → OpenRouter :free`.
И `free-strong`: `Gemini Pro → Mistral Devstral → OpenRouter (сильная :free)`.
Потом в `machine.config.json` проекта впиши имя комбо в `engines.free.model` / `engines.free-strong.model`.

Проверить, что модель отвечает в формате Claude:
```powershell
powershell -File scripts\doctor.ps1 -Ping -Model free-coder
```

## Вдвоём — вдвое больше бесплатных лимитов
У напарника свой OmniRoute и **свои** аккаунты провайдеров. Бесплатные квоты считаются на аккаунт,
поэтому, раздав задачи на два ноутбука, вы получаете двойной бесплатный объём (см. team.md).

## AxForge (26.11.2026)
- **(27.11.2026) AxForge убран: на новом аккаунте бесплатные токены даются только после проверки карты — по правилам не подключаем.** Движок `free-axforge` удалён из лестницы, в ревью и критике заменён на `cf/@cf/meta/llama-4-scout-17b-16e-instruct`.
- 3 млн токенов каждые 30 дней на все модели, без карты. Ключ `AXFORGE_API_KEY` в `.env.local`.
- В OmniRoute: свой провайдер (openai-compatible) с префиксом `axforge/`, подключение `axforge-hackathon`.
- Модели: qwen3.8-27b, qwen3.8-flash-next, mimo-v2.6-flash, xev-latest (все проверены).
- В наборе: движок `free-axforge` только в лестнице + запасной в ревью и критике — лимит маленький, беречь.
