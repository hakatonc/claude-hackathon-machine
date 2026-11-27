<#
  Проверка задач ДО запуска исполнителей (run-batch вызывает сам; можно и вручную):
   1) Владельцы файлов: две задачи одной волны не должны иметь общих файлов в allowed (идея ruah-dev/ruah-orch:
      пересечения отклоняются при создании задач, а не ловятся конфликтом при слиянии).
      Защищённые файлы (protectedPaths: package.json, контракт, приёмочные тесты) — только задачам critical (их делает Claude).
   2) Качество ТЗ: нет размытых слов, есть обязательные разделы, есть allowed и test, есть приёмочный тест тимлида.
   3) Зависимости: нет ссылок на несуществующие задачи и циклов.
  Выход: 0 — можно запускать; 1 — есть ошибки (список по-русски).
  Пример: powershell -File check-tasks.ps1 [-Root C:\proj] [-Tasks T01,T02]
#>
param([string]$Root, [string[]]$Tasks)
. "$PSScriptRoot\common.ps1"
$Root = Get-ProjectRoot $Root
$cfg = Get-MachineConfig $Root
$all = @(Get-AllTasks $Root)
$sel = if ($Tasks) { @($all | Where-Object { $_.Id -in $Tasks }) } else { $all }
$errors = New-Object System.Collections.Generic.List[string]
$warns = New-Object System.Collections.Generic.List[string]
$ids = @($all.Id)
$protected = @($cfg.protectedPaths)

# --- 3. Зависимости и уровни (волны) ---
$level = @{}
function Get-Level($t, $stack) {
    if ($level.ContainsKey($t.Id)) { return $level[$t.Id] }
    if ($stack -contains $t.Id) { $errors.Add("Цикл зависимостей: $(($stack + $t.Id) -join ' → ')"); return 0 }
    $lv = 0
    foreach ($d in $t.Depends) {
        $dt = $all | Where-Object { $_.Id -eq $d } | Select-Object -First 1
        if (-not $dt) { $errors.Add("$($t.Id): зависит от несуществующей задачи $d"); continue }
        $lv = [Math]::Max($lv, (Get-Level $dt ($stack + $t.Id)) + 1)
    }
    $level[$t.Id] = $lv; return $lv
}
foreach ($t in $all) { [void](Get-Level $t @()) }

# --- 1. Владельцы файлов ---
function Test-Overlap($a, $b) {
    foreach ($pa in $a.Allowed) { foreach ($pb in $b.Allowed) {
        $la = $pa -replace '\\', '/'; $lb = $pb -replace '\\', '/'
        if ($la -eq $lb) { return $la }
        if ($la -notmatch '[*?]' -and (Test-AllowedFile $la @($lb))) { return $la }
        if ($lb -notmatch '[*?]' -and (Test-AllowedFile $lb @($la))) { return $lb }
    } }
    return $null
}
$byLevel = $sel | Group-Object { $level[$_.Id] }
foreach ($g in $byLevel) {
    $list = @($g.Group)
    for ($i = 0; $i -lt $list.Count; $i++) { for ($j = $i + 1; $j -lt $list.Count; $j++) {
        $f = Test-Overlap $list[$i] $list[$j]
        if ($f) { $errors.Add("Волна $($g.Name): $($list[$i].Id) и $($list[$j].Id) обе правят '$f' — конфликт при слиянии. Отдай файл одной задаче или поставь depends.") }
    } }
}
foreach ($t in $sel) {
    if ($t.Critical) { continue }
    foreach ($p in $t.Allowed) {
        $lp = $p -replace '\\', '/'
        if ($protected -and ($lp -in $protected -or ($lp -notmatch '[*?]' -and (Test-AllowedFile $lp $protected)))) {
            $errors.Add("$($t.Id): в allowed защищённый файл '$lp' — его пишет только тимлид (Claude). Убери из allowed или сделай задачу critical.")
        }
    }
}

# --- 2. Качество ТЗ ---
$vague = 'например|и т\.\s?п\.|и т\.\s?д\.|по желанию|при необходимости|как-нибудь|на твоё усмотрение|на ваше усмотрение|что-то вроде|и другие|etc\.'
$need = @('## Цель', '## Что сделать', '## Сценарии приёмки', '## Готово, когда')
foreach ($t in $sel) {
    if ($t.Engine -eq 'lead') { continue }
    $body = $t.Text -replace '(?s)^\s*---.*?---', ''
    $m = [regex]::Matches($body, $vague, 'IgnoreCase')
    if ($m.Count -gt 0) { $errors.Add("$($t.Id): размытые слова в ТЗ ($((@($m | ForEach-Object { $_.Value }) | Select-Object -Unique) -join ', ')) — исполнитель будет угадывать. Перепиши точно.") }
    foreach ($s in $need) { if ($body -notmatch [regex]::Escape($s)) { $errors.Add("$($t.Id): нет раздела '$s'") } }
    if ($t.Allowed.Count -eq 0) { $errors.Add("$($t.Id): пустой allowed — исполнитель сможет править что угодно") }
    if (-not $t.Test -and -not $cfg.testCommand) { $errors.Add("$($t.Id): нет команды проверки test") }
    $scen = ([regex]::Matches($body, 'КОГДА')).Count
    if ($scen -lt 2) { $warns.Add("$($t.Id): всего $scen сценариев КОГДА→ТОГДА — мало, нужны и успех, и ошибка") }
    if (-not $t.Critical -and $t.Role -eq 'implement') {
        $acc = @(Get-ChildItem (Join-Path $Root 'tests\acceptance') -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -match "^$([regex]::Escape($t.Id))\.accept\." })
        if ($acc.Count -eq 0) { $warns.Add("$($t.Id): нет приёмочного теста тимлида tests/acceptance/$($t.Id).accept.* — исполнитель сам напишет тесты под свой код") }
    }
}

foreach ($w in $warns) { Write-Output "ПРЕДУПРЕЖДЕНИЕ: $w" }
foreach ($e in $errors) { Write-Output "ОШИБКА: $e" }
if ($errors.Count -gt 0) { Write-Output "Итог: $($errors.Count) ошибок — исправь задачи до запуска."; exit 1 }
Write-Output "Итог: задачи в порядке ($($sel.Count) шт., предупреждений: $($warns.Count))."
exit 0
