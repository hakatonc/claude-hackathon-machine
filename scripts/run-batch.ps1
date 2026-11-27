<#
  Волна исполнителей: запускает готовые задачи параллельно (не больше -Parallel одновременно).
  Готова = не слита, не lead, все depends уже слиты.
  -AutoMerge: успешные задачи сразу сливаются в main (с прогоном общих тестов), и следующие
  зависимые задачи стартуют сами. Тимлиду остаются только провалы.
  Пример: powershell -File run-batch.ps1 [-Tasks T01,T02] [-Parallel 3] [-AutoMerge]
#>
param(
    [string[]]$Tasks,
    [int]$Parallel = 0,
    [string]$Root,
    [switch]$AutoMerge,
    [switch]$IncludeFailed,  # перезапускать и провалившиеся (по умолчанию — только новые)
    [switch]$AutoEscalate,   # провал → та же задача автоматически уходит следующей модели из "ladder"
    [switch]$SkipCheck,      # не запускать check-tasks.ps1 перед волной
    [switch]$SkipPreflight   # не проверять OmniRoute перед волной
)
. "$PSScriptRoot\common.ps1"
$Root = Get-ProjectRoot $Root
$cfg = Get-MachineConfig $Root
if ($Parallel -le 0) { $Parallel = [int]$cfg.maxParallel }
$Tasks = @($Tasks | ForEach-Object { $_ -split ',' } | Where-Object { $_ })

$doneStatuses = @('merged')
$failStatuses = @('failed', 'scope_violation', 'no_changes', 'timeout', 'review_failed', 'stalled', 'looping', 'gate_failed', 'quality_failed')
$launched = @{}
$jobs = @{}
$escalations = New-Object System.Collections.Queue
$lastSig = @{}
$ladder = @($cfg.ladder | Where-Object { $_ })

# Следующая ступень лестницы после движка, на котором задача провалилась (только бесплатные ступени из config.ladder)
function Get-NextEngine([string]$current, [string]$taskEngine) {
    $i = [array]::IndexOf($ladder, $current)
    if ($i -lt 0) { $i = [array]::IndexOf($ladder, $taskEngine) }
    if ($i -lt 0) { $i = [array]::IndexOf($ladder, 'free-strong') - 1 }   # спец-движок (vision/long…) → дальше по общей лестнице
    for ($j = $i + 1; $j -lt $ladder.Count; $j++) {
        if (-not (Test-Quarantined $Root $ladder[$j])) { return $ladder[$j] }   # пожарный: пропускаем движки в карантине
    }
    # Все бесплатные ступени в карантине (лимиты кончились у всех) → резерв Claude, работа не встаёт
    $allDown = @($ladder | Where-Object { -not (Test-Quarantined $Root $_) }).Count -eq 0
    if ($allDown -and $cfg.claudeFallback -and $cfg.claudeFallback.enabled -and $current -notlike 'claude-*') {
        Add-Content -Path (Join-Path $Root 'runs\_firefighter.log') -Value ("{0}  РЕЗЕРВ: вся бесплатная лестница в карантине → {1}" -f (Get-Date -Format s), $cfg.claudeFallback.default) -Encoding UTF8
        return $cfg.claudeFallback.default
    }
    return $null
}

# Каждый запуск — с чистой копии текущего main (-Reset): иначе новая модель наследует коммит прошлой попытки
# вместе с её лишними файлами, и «выход за рамки» повторяется на всей лестнице (найдено на репетиции 26.11)
function Start-TaskJob([string]$id, [string]$engine) {
    $script:jobs[$id] = Start-Job -ScriptBlock {
        param($script, $id, $root, $engine)
        if ($engine) { & powershell -NoProfile -ExecutionPolicy Bypass -File $script -Id $id -Root $root -Engine $engine -Reset }
        else { & powershell -NoProfile -ExecutionPolicy Bypass -File $script -Id $id -Root $root -Reset }
    } -ArgumentList $runTask, $id, $Root, $engine
}

function Get-Status($id) { $r = Get-TaskResult $Root $id; if ($r) { $r.status } else { 'new' } }

function Get-ReadyTasks {
    $all = Get-AllTasks $Root
    $all | Where-Object {
        $t = $_
        $st = Get-Status $t.Id
        ($Tasks.Count -eq 0 -or $Tasks -contains $t.Id) -and
        $t.Engine -ne 'lead' -and
        -not $launched.ContainsKey($t.Id) -and
        ($st -eq 'new' -or ($IncludeFailed -and $st -in $failStatuses)) -and
        (@($t.Depends | Where-Object { (Get-Status $_) -notin $doneStatuses }).Count -eq 0)
    }
}

# Проверка задач до старта: владельцы файлов, размытые ТЗ, зависимости (check-tasks.ps1)
if (-not $SkipCheck) {
    $chk = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'check-tasks.ps1') -Root $Root
    $chk | ForEach-Object { Write-Output $_ }
    if ($LASTEXITCODE -ne 0) { Write-Output 'Волна НЕ запущена: исправь задачи (или -SkipCheck, если уверен).'; exit 1 }
}
# Бесплатные модели живы? Одна проверка до старта. Иначе все ступени падают за секунды и задача «сгорает» до Codex (репетиция 2:
# OmniRoute потерял ключ шифрования → все провайдеры 401, обе задачи дошли до 6-й ступени за 2 минуты)
function Test-FreeAlive {
    $models = @($ladder | Where-Object { $cfg.engines.$_ -and $cfg.engines.$_.type -eq 'claude-omniroute' -and -not (Test-Quarantined $Root $_) } |
        Select-Object -First 3 | ForEach-Object { $cfg.engines.$_.model; $cfg.engines.$_.fallbackModel } | Where-Object { $_ })
    if (-not $models) { return $true }   # бесплатных ступеней нет — проверять нечего
    return [bool](Invoke-FreeModel -Models $models -Prompt 'Ответь одним словом: работает' -MaxTokens 300 -TimeoutSec 60)
}
if (-not $SkipPreflight -and -not (Test-FreeAlive)) {
    Write-Output 'Волна НЕ запущена: ни одна бесплатная модель не отвечает через OmniRoute.'
    Write-Output '  Проверь: doctor.ps1 -Ping (OmniRoute запущен? ключи провайдеров в панели живые? STORAGE_ENCRYPTION_KEY в ~/.omniroute/.env?)'
    exit 1
}
# Движки с исчерпанным лимитом — сразу в долгий карантин, чтобы волна не тратила на них попытки
if (-not $SkipPreflight) {
    $longMin = if ($cfg.firefighter -and $cfg.firefighter.limitQuarantineMin) { [int]$cfg.firefighter.limitQuarantineMin } else { 120 }
    $toCheck = @(@($ladder) + @($cfg.tiers.PSObject.Properties | ForEach-Object { $_.Value }) | Where-Object { $_ -and -not (Test-Quarantined $Root $_) } | Select-Object -Unique)
    foreach ($l in @(Find-LimitedEngines $toCheck $cfg)) {
        Set-Quarantine $Root $l.engine $longMin "проверка перед волной: лимит $($l.model) ($($l.reason))"
        Write-Output ("пропуск {0,-12} лимит {1} исчерпан → карантин на {2} мин" -f $l.engine, $l.model, $longMin)
    }
}
$fastFails = 0   # подряд быстрых провалов (< 1 мин) — признак, что лёг шлюз, а не модель
Write-Output "Волна: до $Parallel исполнителей параллельно. Проект: $Root"
$runTask = Join-Path $PSScriptRoot 'run-task.ps1'
$mergeTask = Join-Path $PSScriptRoot 'merge-task.ps1'

while ($true) {
    # завершённые задания
    foreach ($id in @($jobs.Keys)) {
        $j = $jobs[$id]
        if ($j.State -in @('Completed', 'Failed', 'Stopped')) {
            $out = Receive-Job $j -ErrorAction SilentlyContinue 2>&1 | Out-String
            Remove-Job $j -Force
            $jobs.Remove($id)
            $line = ($out -split "`r?`n" | Where-Object { $_ -match "^$id\s" } | Select-Object -Last 1)
            if (-not $line) { $line = "$id  ошибка запуска: " + (($out -split "`r?`n" | Where-Object { $_ }) | Select-Object -Last 2) -join ' ' }
            Write-Output $line
            $st = Get-Status $id
            if ($AutoMerge -and $st -eq 'passed') {
                & powershell -NoProfile -ExecutionPolicy Bypass -File $mergeTask -Id $id -Root $Root
            }
            if ($AutoEscalate -and $st -in $failStatuses) {
                $res = Get-TaskResult $Root $id
                $task = Get-Task $Root $id
                # Одна и та же ошибка на двух моделях подряд → дело не в модели (плохое ТЗ/окружение): не жечь лестницу
                $failLine = ([regex]::Match([string]$res.testTail, '(?m)^.*(✖|FAIL|Error|AssertionError).*$')).Value.Trim()
                $sig = "$($res.status)|$((@($res.outOfScope) | Sort-Object) -join ',')|$failLine"
                # ошибка провайдера (429, модель не найдена, застой) — не про задачу: такие провалы в подписи не участвуют
                $repeat = (-not $res.providerError) -and $lastSig.ContainsKey($id) -and $lastSig[$id] -eq $sig
                if (-not $res.providerError) { $lastSig[$id] = $sig }
                # Важная задача (critical) не спускается на бесплатные модели: её разбирает тимлид
                $next = if ($task.Critical -or $repeat) { $null } else { Get-NextEngine $res.engine $task.Engine }
                # 3 быстрых провала подряд → проверить шлюз; лёг — дальше не повышать (не жечь Codex и Claude)
                if ($res.minutes -ne $null -and [double]$res.minutes -lt 1) { $fastFails++ } else { $fastFails = 0 }
                $gatewayDown = $false
                if ($next -and $fastFails -ge 3 -and -not (Test-FreeAlive)) { $next = $null; $gatewayDown = $true }
                if ($gatewayDown) { Write-Output ("стоп   {0,-6} бесплатные модели не отвечают (провалы за секунды) — шлюз OmniRoute лёг, проверь doctor.ps1 -Ping" -f $id) }
                elseif ($task.Critical) { Write-Output ("стоп   {0,-6} важная задача не прошла у Claude — разбирает тимлид (/hack-fix)" -f $id) }
                elseif ($repeat) { Write-Output ("стоп   {0,-6} та же ошибка у второй модели подряд — проблема в ТЗ или окружении, нужен тимлид (/hack-fix)" -f $id) }
                elseif ($next) { $escalations.Enqueue(@{ id = $id; engine = $next }); Write-Output ("эскал. {0,-6} {1} → {2}" -f $id, $res.engine, $next) }
                else { Write-Output ("стоп   {0,-6} бесплатные модели закончились — нужен тимлид (/hack-fix)" -f $id) }
            }
        }
    }
    # новые запуски: сначала эскалации, потом новые задачи
    while ($escalations.Count -gt 0 -and $jobs.Count -lt $Parallel) {
        $e = $escalations.Dequeue()
        Start-TaskJob $e.id $e.engine
        Write-Output ("старт  {0,-6} engine: {1} (повышение)" -f $e.id, $e.engine)
    }
    $free = $Parallel - $jobs.Count
    # Мало свободной памяти (8 ГБ ноутбук: на репетиции 27.11 падало до 0,56 ГБ при 3 исполнителях) →
    # новых не запускаем, пока идёт хотя бы один; ждём, когда память освободится
    $freeGb = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 2)
    if ($jobs.Count -gt 0 -and $freeGb -lt 1.2 -and $free -gt 0) {
        if (-not $script:lowMemSaid) { Write-Output ("память: свободно {0} ГБ — новых исполнителей пока не запускаю" -f $freeGb); $script:lowMemSaid = $true }
        $free = 0
    } elseif ($freeGb -ge 1.2) { $script:lowMemSaid = $false }
    if ($free -gt 0) {
        $n = 0
        foreach ($t in @(Get-ReadyTasks | Select-Object -First $free)) {
            # Пауза между стартами: прошлая задача успевает записать свой движок, и выбор по роли разносит их
            if ($n++ -gt 0) { Start-Sleep -Seconds 4 }
            $launched[$t.Id] = $true
            Start-TaskJob $t.Id $null
            Write-Output ("старт  {0,-6} engine: {1}" -f $t.Id, $(if ($t.Critical) { "$(if ($cfg.criticalEngine) { $cfg.criticalEngine } else { 'claude-sonnet' }) (важная)" } elseif ($t.Engine) { $t.Engine } else { "по роли $($t.Agent)" }))
        }
    }
    if ($jobs.Count -eq 0 -and $escalations.Count -eq 0 -and @(Get-ReadyTasks).Count -eq 0) { break }
    Start-Sleep -Seconds 3
}

Write-Output "--- итог волны ---"
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'status.ps1') -Root $Root -Short
