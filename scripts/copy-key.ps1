# Скопировать ключ из .env.local в буфер обмена, не показывая его на экране.
# Пример: copy-key.ps1 GEMINI_API_KEY   → дальше Ctrl+V в поле панели OmniRoute.
# Через 60 секунд буфер очищается, чтобы ключ не остался в нём.
param([Parameter(Mandatory)] [string]$Name, [int]$ClearAfterSec = 60)
$envFile = Join-Path (Split-Path $PSScriptRoot -Parent) '.env.local'
if (-not (Test-Path $envFile)) { Write-Output "Нет файла $envFile"; exit 1 }
$line = Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -match "^\s*$([regex]::Escape($Name))\s*=" } | Select-Object -First 1
if (-not $line) {
    $names = (Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -match '^\s*[A-Z0-9_]+\s*=' } | ForEach-Object { ($_ -split '=')[0].Trim() }) -join ', '
    Write-Output "Ключа $Name нет в .env.local. Есть: $names"; exit 1
}
$v = ($line -replace '^[^=]*=', '').Trim().Trim('"')
if (-not $v) { Write-Output "$Name пустой"; exit 1 }
Set-Clipboard -Value $v
Write-Output "$Name скопирован в буфер ($($v.Length) символов). Вставь Ctrl+V. Буфер очистится через $ClearAfterSec с."
# очистка: дочерний процесс получает ключ через переменную окружения (не в командной строке) и стирает буфер, только если там всё ещё он
$env:CK_CLIP = $v
Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', "Start-Sleep $ClearAfterSec; if ((Get-Clipboard) -eq `$env:CK_CLIP) { Set-Clipboard -Value ' ' }"
Remove-Item Env:CK_CLIP
