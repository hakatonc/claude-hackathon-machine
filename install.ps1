# Установка команд /hack-* и субагентов в ~/.claude (с резервной копией).
# Вход в Claude, ключи, история и settings.json НЕ трогаются.
$ErrorActionPreference = 'Stop'
$kit = $PSScriptRoot
$home2 = Join-Path $HOME '.claude'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = Join-Path $home2 "backups\kit-$stamp"
New-Item -ItemType Directory -Force $backup | Out-Null

# Роль тимлида живёт в CLAUDE.md каждого проекта (template), глобально — только команды и субагенты.
$items = @()
Get-ChildItem (Join-Path $kit 'global\agents') -File | ForEach-Object { $items += @{ src = "global\agents\$($_.Name)"; dst = "agents\$($_.Name)" } }
Get-ChildItem (Join-Path $kit 'global\skills') -Directory | ForEach-Object { $items += @{ src = "global\skills\$($_.Name)"; dst = "skills\$($_.Name)" } }

foreach ($i in $items) {
    $s = Join-Path $kit $i.src; $d = Join-Path $home2 $i.dst
    if (Test-Path $d) {
        $b = Join-Path $backup $i.dst
        New-Item -ItemType Directory -Force (Split-Path $b -Parent) | Out-Null
        Copy-Item -Recurse -Force $d $b
        Remove-Item -Recurse -Force $d
    }
    New-Item -ItemType Directory -Force (Split-Path $d -Parent) | Out-Null
    Copy-Item -Recurse -Force $s $d
    Write-Output "  установлено: ~/.claude/$($i.dst)"
}
# Опыт хакатонов: ставится один раз, дальше его ведёт /hack-learn (не перезаписываем)
$inst = Join-Path $home2 'hack-instincts.md'
if (-not (Test-Path $inst)) { Copy-Item (Join-Path $kit 'global\hack-instincts.md') $inst; Write-Output "  установлено: ~/.claude/hack-instincts.md" }
if (-not (Test-Path (Join-Path $kit '.env.local'))) {
    Copy-Item (Join-Path $kit '.env.example') (Join-Path $kit '.env.local')
    Write-Output "  создан .env.local — впиши OMNIROUTE_API_KEY"
}
Write-Output "Резервная копия старых файлов: $backup"
Write-Output "Откат: скопируй файлы из резервной копии обратно в ~/.claude"
Write-Output "Дальше: powershell -File `"$kit\scripts\doctor.ps1`""
