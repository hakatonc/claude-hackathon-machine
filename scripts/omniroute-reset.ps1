# Полный сброс OmniRoute «как после установки» — перед переездом на новую почту.
# Удаляет ВСЕ данные OmniRoute: подключения провайдеров и их ключи, свои провайдеры,
# API-ключи самого OmniRoute, журналы запросов, ключ шифрования, резервные копии базы.
# Сама программа (npm-пакет) и задача автозапуска остаются.
#
# Без -Yes только показывает, что будет удалено. С -Yes — удаляет и запускает чистый сервер.
#   powershell -ExecutionPolicy Bypass -File scripts\omniroute-reset.ps1
#   powershell -ExecutionPolicy Bypass -File scripts\omniroute-reset.ps1 -Yes
param([switch]$Yes)
$ErrorActionPreference = 'Stop'
$data = Join-Path $env:USERPROFILE '.omniroute'
$port = 20128

Write-Host "Папка данных OmniRoute: $data"
if (Test-Path $data) {
  Get-ChildItem $data -Force | ForEach-Object {
    $size = if ($_.PSIsContainer) { (Get-ChildItem $_.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum } else { $_.Length }
    '  {0,-40} {1,8:N1} МБ' -f $_.Name, ($size / 1MB)
  }
} else { Write-Host '  (папки нет — уже чисто)' }

if (-not $Yes) {
  Write-Host "`nЭто только просмотр. Для удаления запустить с -Yes." -ForegroundColor Yellow
  exit 0
}

# 1. Остановить сервер
Write-Host "`n1. Останавливаю OmniRoute..."
try { & omniroute stop 2>$null | Out-Null } catch {}
Start-Sleep -Seconds 2
Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue |
  ForEach-Object { Stop-Process -Id $_.OwningProcess -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 2
if (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue) { throw "Порт $port всё ещё занят — сервер не остановился" }

# 2. Удалить все данные
Write-Host '2. Удаляю данные...'
if (Test-Path $data) { Remove-Item $data -Recurse -Force }
if (Test-Path $data) { throw "Не удалось удалить $data (файл занят?)" }

# 3. Только безопасные настройки (не аккаунты, не ключи); ключ шифрования сервер создаст сам
New-Item -ItemType Directory -Force $data | Out-Null
"OMNIROUTE_SERVER_HOST=127.0.0.1`nREQUIRE_API_KEY=true`n" | Set-Content (Join-Path $data '.env') -Encoding ascii -NoNewline

# 4. Пароль из пакета не должен возвращаться (после npm-обновления строка INITIAL_PASSWORD появляется снова)
$pkgEnv = Join-Path $env:APPDATA 'npm\node_modules\omniroute\.env'
if (Test-Path $pkgEnv) {
  $t = Get-Content $pkgEnv -Raw
  if ($t -match '(?m)^INITIAL_PASSWORD=') {
    ($t -replace '(?m)^INITIAL_PASSWORD=', '# disabled by kit: INITIAL_PASSWORD=') | Set-Content $pkgEnv -Encoding utf8 -NoNewline
    Write-Host '   строка INITIAL_PASSWORD в пакете отключена'
  }
}

# 5. Запустить чистый сервер (как задача автозапуска)
Write-Host '3. Запускаю чистый OmniRoute...'
Start-ScheduledTask -TaskName 'OmniRoute (translator)' -ErrorAction SilentlyContinue
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
  Start-Sleep -Seconds 2
  try { Invoke-WebRequest "http://127.0.0.1:$port/api/settings" -UseBasicParsing -TimeoutSec 3 | Out-Null; $ok = $true; break } catch {}
}
if (-not $ok) { Write-Host "   Сервер не ответил за 60 с — запустить вручную: omniroute serve" -ForegroundColor Yellow; exit 1 }

$prov = (Invoke-RestMethod "http://127.0.0.1:$port/api/providers" -TimeoutSec 5)
$n = @($prov.connections + $prov.providers | Where-Object { $_ }).Count
Write-Host "   Готово: OmniRoute чистый, подключений провайдеров: $n" -ForegroundColor Green
Write-Host @"

Дальше (пользователь):
  1. Открыть http://127.0.0.1:20128 — задать новый пароль панели (или выключить вход в настройках безопасности).
  2. API Keys -> создать ключ -> вставить в claude-hackathon-kit\.env.local (OMNIROUTE_API_KEY).
  3. Providers -> подключить провайдеров с новой почты (ключи-инструкция.md).
  4. Сказать Claude «подключил» — он проверит doctor.ps1 и лестницу.
"@
