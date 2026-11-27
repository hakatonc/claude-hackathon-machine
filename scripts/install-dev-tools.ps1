# Ставит программы для хакатона через winget. Запускаешь ты сам (правило: программы ставит пользователь).
#   powershell -ExecutionPolicy Bypass -File scripts\install-dev-tools.ps1          # обязательные
#   powershell -ExecutionPolicy Bypass -File scripts\install-dev-tools.ps1 -All     # + по желанию
# Уже стоящие программы winget пропустит. Если попросит права администратора — нажми «Да».
param([switch]$All)
$ErrorActionPreference = 'Continue'

$must = @(
  @{ id = 'GitHub.cli';              why = 'gh: репозитории, PR, релизы, секреты из командной строки' },
  @{ id = 'Cloudflare.cloudflared';  why = 'туннель: жюри открывает твоё демо по ссылке' },
  @{ id = 'PocketBase.PocketBase';   why = 'бэкенд одним файлом: БД + вход + файлы + админка' },
  @{ id = 'jqlang.jq';               why = 'разбор JSON в скриптах и при проверке API' },
  @{ id = 'BurntSushi.ripgrep.MSVC'; why = 'быстрый поиск по коду' },
  @{ id = 'Gitleaks.Gitleaks';       why = 'проверка, что ключи не попали в репозиторий' },
  @{ id = 'astral-sh.uv';            why = 'Python-бэкенд (FastAPI) ставится за секунды' },
  @{ id = 'pnpm.pnpm';               why = 'быстрая установка npm-пакетов, экономит диск' }
)
$optional = @(
  @{ id = 'Bruno.Bruno';                           why = 'ручная проверка API (аналог Postman, без облака)' },
  @{ id = 'DBBrowserForSQLite.DBBrowserForSQLite'; why = 'посмотреть SQLite-базу глазами' },
  @{ id = 'sharkdp.fd';                            why = 'быстрый поиск файлов' },
  @{ id = '7zip.7zip';                             why = 'архивы' }
)

$list = $must; if ($All) { $list += $optional }
$ok = @(); $fail = @()
foreach ($p in $list) {
  Write-Host ""; Write-Host "==> $($p.id) — $($p.why)" -ForegroundColor Cyan
  winget install --id $p.id --exact --silent --accept-package-agreements --accept-source-agreements
  # 0 = поставлено, -1978335189 = уже стоит / обновлений нет
  if ($LASTEXITCODE -eq 0 -or $LASTEXITCODE -eq -1978335189) { $ok += $p.id } else { $fail += "$($p.id) (код $LASTEXITCODE)" }
}

# MCP-серверы глобально: через npx они стартуют 26–33 с и Claude Code обрывает их по таймауту (найдено на репетиции)
foreach ($pkg in '@playwright/mcp@0.0.86', '@upstash/context7-mcp@4.8.0') {
  Write-Host ""; Write-Host "==> npm -g $pkg — быстрый старт MCP-сервера" -ForegroundColor Cyan
  npm i -g $pkg --no-audit --no-fund
  if ($LASTEXITCODE -eq 0) { $ok += $pkg } else { $fail += $pkg }
}

Write-Host ""; Write-Host "Готово: $($ok.Count)" -ForegroundColor Green
if ($fail) { Write-Host "Не вышло: $($fail -join ', ')" -ForegroundColor Yellow }
Write-Host @"

Дальше (один раз, вручную):
 1. Закрой и открой терминал заново (чтобы обновился PATH).
 2. gh auth login        -> GitHub.com -> HTTPS -> войти через браузер
 3. Аккаунты (бесплатные, вход через GitHub): supabase.com, render.com; Cloudflare — npx wrangler login
 4. Скажи Claude «программы поставил» — он проверит.
"@
