# Сохранить ключ из буфера обмена в .env.local, не показывая его (запасная копия ключей провайдеров OmniRoute).
# Пример: скопировал ключ на сайте Groq → save-key.ps1 GROQ_API_KEY
param([Parameter(Mandatory)] [ValidatePattern('^[A-Z0-9_]+$')] [string]$Name)
$envFile = Join-Path (Split-Path $PSScriptRoot -Parent) '.env.local'
$v = ((Get-Clipboard) -join '').Trim()
if ($v.Length -lt 16 -or $v -match '\s') { Write-Output "В буфере не похоже на ключ ($($v.Length) символов). Скопируй ключ ещё раз."; exit 1 }
$lines = @(if (Test-Path $envFile) { Get-Content $envFile -Encoding UTF8 })
$found = $false
$lines = @($lines | ForEach-Object { if ($_ -match "^\s*$Name\s*=") { $found = $true; "$Name=$v" } else { $_ } })
if (-not $found) { $lines += "$Name=$v" }
[IO.File]::WriteAllLines($envFile, $lines, [Text.UTF8Encoding]::new($true))
Write-Output "$Name $(if ($found) { 'обновлён' } else { 'добавлен' }) в .env.local ($($v.Length) символов, начало: $($v.Substring(0,4))…)"
