<#
  Публичная ссылка для показа жюри: быстрый туннель Cloudflare (без аккаунта и без карты).
  Работает, пока открыт этот процесс и ноутбук включён. Адрес меняется при каждом запуске.
  Берёт установленный cloudflared (winget Cloudflare.cloudflared); если его нет — unjs/untun через npx.
  Пример: powershell -File demo-tunnel.ps1 -Port 5173
#>
param([Parameter(Mandatory)][int]$Port)
$ErrorActionPreference = 'Continue'
try { Invoke-WebRequest "http://localhost:$Port" -UseBasicParsing -TimeoutSec 5 | Out-Null }
catch {
    # 404/500 от живого сервера — тоже ответ; нет ответа вообще — сервер не запущен
    if (-not $_.Exception.Response) { Write-Output "Приложение на порту $Port не отвечает — сначала запусти его (npm run dev / npm start)."; exit 1 }
}
Write-Output "Поднимаю туннель к http://localhost:$Port ... Ссылка вида https://xxxx.trycloudflare.com появится ниже."
Write-Output "Проверь её с телефона. Не закрывай это окно до конца показа."
$cf = Get-Command cloudflared -ErrorAction SilentlyContinue
if (-not $cf) { $p = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links\cloudflared.exe'; if (Test-Path $p) { $cf = $p } }
if ($cf -is [System.Management.Automation.CommandInfo]) { $cf = $cf.Source }
if ($cf) { & $cf tunnel --no-autoupdate --url "http://localhost:$Port" }
else { & npx --yes untun@0.2.2 tunnel "http://localhost:$Port" }
