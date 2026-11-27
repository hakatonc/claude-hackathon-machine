<#
  Слияние проверенной задачи task/<Id> в main с прогоном общих тестов.
  Если общие тесты падают — слияние откатывается, статус merge_failed.
  -MarkDone: отметить задачу (обычно engine: lead) слитой без ветки.
#>
param(
    [Parameter(Mandatory)] [string]$Id,
    [string]$Root,
    [switch]$MarkDone,
    [switch]$SkipTests
)
. "$PSScriptRoot\common.ps1"
$Root = Get-ProjectRoot $Root
$cfg = Get-MachineConfig $Root
$main = $cfg.mainBranch
$res = Get-TaskResult $Root $Id
if (-not $res) { $res = [pscustomobject]@{ id = $Id } }

function Set-Status($s) {
    $res | Add-Member -NotePropertyName status -NotePropertyValue $s -Force
    $res | Add-Member -NotePropertyName mergedAt -NotePropertyValue (Get-Date).ToString('s') -Force
    Save-TaskResult $Root $Id $res
}

if ($MarkDone) {
    # -MarkDone — только для задач engine: lead (тимлид коммитит прямо в main). Ветка исполнителя с несли́тыми коммитами → отказ (репетиция 2)
    $ahead = (Invoke-Git -C $Root rev-list --count "$main..task/$Id" 2>$null)
    if ($LASTEXITCODE -eq 0 -and [int]$ahead -gt 0) { throw "У task/$Id есть $ahead несли́тых коммит(ов). -MarkDone ничего не сливает — запусти merge-task.ps1 -Id $Id без -MarkDone." }
    Set-Status 'merged'; Write-Output "$Id отмечена как слитая"; exit 0
}

$cur = (Invoke-Git -C $Root rev-parse --abbrev-ref HEAD).Trim()
if ($cur -ne $main) { throw "В корне проекта должна быть ветка $main (сейчас $cur)." }
# graphify-out/ пересобирает фоновый хук graphify после каждого коммита — это не «грязь» (репетиция 2)
$dirty = @(Invoke-Git -C $Root status --porcelain --untracked-files=no | Where-Object { $_ -and $_ -notmatch '^\s*\S+\s+"?graphify-out/' })
if ($dirty.Count -gt 0) { throw "В $main есть незакоммиченные изменения — закоммить их перед слиянием." }
# карта graphify пересоберётся после коммита слияния — её локальные правки сбрасываем, чтобы merge не споткнулся
Invoke-Git -C $Root checkout -q -- graphify-out 2>&1 | Out-Null

$before = (Invoke-Git -C $Root rev-parse HEAD).Trim()
Invoke-Git -C $Root merge -q --no-ff "task/$Id" -m "merge $Id" 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
    Invoke-Git -C $Root merge --abort 2>&1 | Out-Null
    Set-Status 'merge_conflict'; Write-Output "$Id конфликт слияния — нужно ТЗ на исправление"; exit 1
}

if (-not $SkipTests -and $cfg.testCommand) {
    $log = Join-Path (Get-RunDir $Root $Id) 'merge-test.log'
    $code = Invoke-ShellCommand $cfg.testCommand $Root $log 900
    # Приёмочные тесты всех уже слитых задач + этой: ничего из сделанного не должно сломаться
    if ($code -eq 0) {
        $doneIds = @(Get-AllTasks $Root | Where-Object { $_.Id -eq $Id -or ((Get-TaskResult $Root $_.Id).status -eq 'merged') } | ForEach-Object { $_.Id })
        $alog = Join-Path (Get-RunDir $Root $Id) 'merge-acceptance.log'
        $acode = Invoke-Acceptance $Root $cfg $doneIds $alog
        if ($acode -ne $null -and $acode -ne 0) { $code = $acode; Add-Content -Path $log -Value ("`n===== ПРИЁМОЧНЫЕ ТЕСТЫ =====`n" + (Read-Utf8File $alog)) -Encoding UTF8 }
    }
    if ($code -ne 0) {
        Invoke-Git -C $Root reset -q --hard $before
        $res | Add-Member -NotePropertyName mergeTestTail -NotePropertyValue (Get-Tail $log 30) -Force
        Set-Status 'merge_failed'; Write-Output "$Id общие тесты упали после слияния — откатил"; exit 1
    }
}

Set-Status 'merged'
Remove-TaskWorktree $Root $Id -DeleteBranch
if ($cfg.pushBranches) { Invoke-Git -C $Root push -q origin $main 2>&1 | Out-Null }
Write-Output "$Id слита в $main"
