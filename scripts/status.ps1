# Таблица задач и их статусов. -Short — компактно (для тимлида).
param([string]$Root, [switch]$Short)
. "$PSScriptRoot\common.ps1"
$Root = Get-ProjectRoot $Root
$rows = foreach ($t in (Get-AllTasks $Root)) {
    $r = Get-TaskResult $Root $t.Id
    $st = if ($r) { $r.status } else { 'new' }
    $deps = @($t.Depends | Where-Object { $d = Get-TaskResult $Root $_; -not $d -or $d.status -ne 'merged' })
    if ($st -eq 'new' -and $deps.Count -gt 0) { $st = 'waiting' }
    $lane = switch ($st) {
        'merged' { '5 Слито' } 'passed' { '4 К слиянию' } 'running' { '2 В работе' }
        { $_ -in 'new', 'waiting' } { '1 Очередь' } default { '3 Нужен тимлид' } }
    $eng = if ($r -and $r.engine) { $r.engine } else { $t.Engine }
    [pscustomobject]@{
        lane = $lane; id = $t.Id; status = $st; role = $t.Role; engine = $eng
        try = if ($r -and $r.attempt) { $r.attempt } else { 0 }
        wait = ($deps -join ',')
        title = if ($Short) { '' } else { $t.Title }
    }
}
if (-not $rows) { Write-Output 'Задач нет (tasks/T*.md).'; exit 0 }
$rows = $rows | Sort-Object lane, id
if ($Short) { $rows | Format-Table lane, id, status, engine, try, wait -AutoSize | Out-String -Width 120 | Write-Output }
else { $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Output }
$grp = $rows | Group-Object lane | ForEach-Object { "$($_.Name.Substring(2)): $($_.Count)" }
Write-Output ("Итого — " + ($grp -join ', '))
