# Хостинг демо: постоянная ссылка без ноутбука

Все варианты бесплатные, вход через GitHub. **Аккаунты и первый вход делает человек** (один раз, до хакатона).
Если хостинг не успеваем — туннель `scripts/demo-tunnel.ps1` (работает, пока ноутбук включён).

## Что куда
| Что | Куда | Как |
|---|---|---|
| Фронт: Vite / React / статичный HTML | **Cloudflare** (Workers со статическими файлами — нынешняя замена Pages) | `npm run build`, затем `npx wrangler deploy` (файл `wrangler.jsonc` ниже); адрес `<имя>.<поддомен>.workers.dev` |
| Next.js | Cloudflare — только статический экспорт (`output: 'export'` → папка `out`); с серверными API-маршрутами — целиком на **Render** | как фронт выше / как бэкенд ниже |
| Бэкенд Node / Python / Go | **Render** → Web Service (free) | из GitHub-репозитория, `render.yaml` в корне |
| PocketBase | **Render** (Docker) | Dockerfile ниже; данные стираются при перезапуске → сид при старте |
| База Postgres + вход + файлы | **Supabase** (облако, free) | ключи в переменные окружения Render (и сборки фронта), не в git |

## Особенности бесплатных тарифов (учесть в архитектуре)
- **Render free засыпает** через 15 мин без запросов, первый запрос ~30–60 с. За 5 минут до показа — открыть ссылку, «разбудить».
- **Диск Render free временный**: SQLite/файлы теряются при перезапуске → `npm run seed` в команде старта
  (`startCommand: npm run seed && npm start`) или данные в Supabase.
- Cloudflare: фронт — только статика; вся логика и запросы к ИИ — в бэкенде на Render. Бесплатно: до 20 000 файлов на сайт.
- Адрес API для фронта — переменная окружения (`VITE_API_URL`), не зашитый `localhost`.
- CORS на бэкенде: разрешить адрес фронта на `*.workers.dev`.

## wrangler.jsonc (фронт на Cloudflare, кладётся в папку фронта)
```jsonc
{
  "name": "hack-web",
  "compatibility_date": "2026-11-01",
  "assets": { "directory": "./dist", "not_found_handling": "single-page-application" }
}
```
- Вход — один раз: `npx wrangler login` (откроется браузер, войти в Cloudflare — делает человек).
- `VITE_API_URL` задаётся при сборке: `$env:VITE_API_URL="https://<сервис>.onrender.com"; npm run build`.
- Почему не Vercel: при регистрации требует телефон, номер не принят (27.11.2026). Почему не `wrangler pages deploy`: Cloudflare советует для новых сайтов Workers со статикой, Pages сливается с ними.

## render.yaml (Node, пример для каркаса)
```yaml
services:
  - type: web
    name: hack-api
    runtime: node
    plan: free
    buildCommand: npm ci && npm run build --if-present
    startCommand: npm run seed && npm start
    healthCheckPath: /api/health
    envVars:
      - key: NODE_ENV
        value: production
```

## Dockerfile для PocketBase
```dockerfile
FROM alpine:3.20
ARG PB_VERSION=0.40.6
RUN apk add --no-cache unzip ca-certificates && \
    wget -q https://github.com/pocketbase/pocketbase/releases/download/v${PB_VERSION}/pocketbase_${PB_VERSION}_linux_amd64.zip -O /tmp/pb.zip && \
    unzip /tmp/pb.zip -d /pb && rm /tmp/pb.zip
COPY pb_migrations /pb/pb_migrations
EXPOSE 8080
CMD ["/pb/pocketbase", "serve", "--http=0.0.0.0:8080"]
```

## Порядок в день хакатона
1. `pre-publish.ps1` зелёный → `git push` (репозиторий на GitHub создаёт `new-project.ps1 -GitHub` или `gh repo create`).
2. Render: New → Blueprint → выбрать репозиторий (читает `render.yaml`).
3. Cloudflare: в папке фронта `$env:VITE_API_URL="<адрес Render>"; npm run build; npx wrangler deploy`.
4. Проверить в инкогнито и с телефона. Ссылку — в README и в форму сдачи.
