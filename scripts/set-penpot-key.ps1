# Берёт ключ Penpot MCP из буфера обмена и записывает его в два места:
#   1) переменную Windows PENPOT_MCP_KEY (для MCP в Claude Code),
#   2) строку PENPOT_ACCESS_TOKEN= в claude-hackathon-kit\.env.local.
# Сам ключ на экран не выводится.
$ErrorActionPreference = 'Stop'
$k = (Get-Clipboard -Raw)
if (-not $k) { Write-Host 'Буфер обмена пуст. Скопируйте ключ в Penpot (значок копирования) и запустите снова.'; exit 1 }
$k = $k.Trim()
if (-not $k.StartsWith('eyJ') -or $k -match '\s') { Write-Host 'В буфере не ключ Penpot (он начинается на eyJ). Скопируйте ключ ещё раз и запустите снова.'; exit 1 }
[Environment]::SetEnvironmentVariable('PENPOT_MCP_KEY', $k, 'User')
$f = Join-Path $PSScriptRoot '..\.env.local'
$lines = [System.Collections.Generic.List[string]](Get-Content $f)
$i = $lines.FindIndex({ param($l) $l -match '^PENPOT_ACCESS_TOKEN=' })
if ($i -ge 0) { $lines[$i] = "PENPOT_ACCESS_TOKEN=$k" } else { $lines.Add("PENPOT_ACCESS_TOKEN=$k") }
Set-Content -Path $f -Value $lines -Encoding utf8
Set-Clipboard -Value ' '
Write-Host ("Готово: ключ записан (длина {0}, конец …{1}). Буфер обмена очищен." -f $k.Length, $k.Substring($k.Length - 4))
