<#
  Запуск одной задачи исполнителем в отдельной ветке task/<Id> (git worktree).
  Итог пишется в runs/<Id>/result.json — тимлид читает только его.
  Пример: powershell -File run-task.ps1 -Id T03 [-Reset] [-Engine free-strong]
#>
param(
    [Parameter(Mandatory)] [string]$Id,
    [string]$Root,
    [string]$Engine,      # переопределить engine из ТЗ
    [switch]$Reset,       # начать задачу заново с текущего main
    [switch]$Quiet
)
. "$PSScriptRoot\common.ps1"

$Root = Get-ProjectRoot $Root
$cfg = Get-MachineConfig $Root
$task = Get-Task $Root $Id
$role = Get-Role $Root $task.Agent
# Важные задачи (critical: yes) делает Claude, а не бесплатные модели (правило пользователя)
$critEngine = if ($cfg.criticalEngine) { $cfg.criticalEngine } else { 'claude-sonnet' }
$engineName = if ($Engine) { $Engine } elseif ($task.Critical -and (-not $task.Engine -or $task.Engine -eq 'free')) { $critEngine } elseif ($task.Engine) { $task.Engine } elseif ($role) { Select-EngineForTier $Root $cfg $role.tier } else { 'free' }
# Пожарный: если выбранный движок в карантине — берём замену из того же уровня/лестницы
if (-not $Engine -and (Test-Quarantined $Root $engineName)) {
    $tierName = if ($role) { $role.tier } else { 'code' }
    $repl = Select-EngineForTier $Root $cfg $tierName
    if ($repl -and $repl -ne $engineName) { $engineName = $repl }
}
if ($engineName -eq 'lead') { throw "Задача $Id помечена engine: lead — её делает тимлид сам." }
$eng = $cfg.engines.$engineName
if (-not $eng) { throw "В machine.config.json нет engine '$engineName'." }

$runDir = Get-RunDir $Root $Id
New-Item -ItemType Directory -Force $runDir | Out-Null
$prev = Get-TaskResult $Root $Id
$attempt = if ($prev -and $prev.attempt) { [int]$prev.attempt + 1 } else { 1 }
# Логи прошлой попытки — в runs/<id>/attempt-N/, иначе новая попытка их затирает и причину провала
# прошлого движка уже не узнать (репетиция 27.11: пропал лог free-coder)
if ($prev -and $prev.attempt -and $prev.status -ne 'running') {
    $old = Join-Path $runDir "attempt-$($prev.attempt)"
    New-Item -ItemType Directory -Force $old | Out-Null
    foreach ($f in 'result.json', 'worker.log', 'worker.err.log', 'test.log', 'acceptance.log', 'review-claude.txt', 'last-message.txt') {
        $src = Join-Path $runDir $f
        if (Test-Path $src) { Copy-Item $src $old -Force }
    }
}
$started = Get-Date
Save-TaskResult $Root $Id ([pscustomobject]@{ id = $Id; status = 'running'; engine = $engineName; attempt = $attempt; started = $started.ToString('s') })

$main = $cfg.mainBranch
$branch = "task/$Id"
$wt = Get-WorktreePath $Root $Id

# --- 1. Рабочая копия -------------------------------------------------------
if ($Reset -or -not (Test-Path $wt)) {
    Remove-TaskWorktree $Root $Id -DeleteBranch
    New-Item -ItemType Directory -Force (Split-Path $wt -Parent) | Out-Null
    Invoke-Git -C $Root worktree add -q -b $branch $wt $main 2>&1 | Out-Null
    if (-not (Test-Path $wt)) { throw "Не удалось создать worktree $wt" }
}
Add-SharedLinks $Root $wt

# --- 2. Промпт: правила + уроки + ТЗ ----------------------------------------
$agents = Read-Utf8File (Join-Path $Root 'AGENTS.md')
$lessons = Read-Utf8File (Join-Path $Root 'lessons.md')
$rules = ''
$lm = [regex]::Match($lessons, '(?s)## Правила\s*(.*?)(\r?\n## |\z)')
if ($lm.Success) { $rules = $lm.Groups[1].Value.Trim() }
$retry = ''
# С -Reset код прошлой попытки выброшен, но причины провала всё равно передаём: иначе следующая ступень
# лестницы повторяет те же ошибки (репетиция 27.11: замечания критика качества терялись при повышении)
if ($prev -and $prev.status -and $prev.status -notin @('running', 'merged')) {
    $fence = '```'
    $how = if ($Reset) { "Код прошлой попытки (другая модель) выброшен — пиши с чистой копии, но не повторяй её ошибки." } else { "Исправь, не начиная с нуля." }
    $retry = "`n# ПРЕДЫДУЩАЯ ПОПЫТКА ПРОВАЛИЛАСЬ ($($prev.status), $($prev.engine))`n$how Хвост проверки:`n$fence`n$($prev.testTail)`n$fence`n"
    if ($prev.outOfScope) { $retry += "Ты изменил файлы вне разрешённых: $($prev.outOfScope -join ', '). Верни их как было.`n" }
    if ($prev.quality -and $prev.status -eq 'quality_failed') { $retry += "Критик качества ($($prev.quality.dept)) поставил $($prev.quality.score)/10. Исправь:`n$(($prev.quality.autoHits) -join '; ')`n$($prev.quality.text)`nПравила: quality/$($prev.quality.dept).md`n" }
    if ($prev.gate -and $prev.gate.reasons) { $retry += "Автопроверка нашла проблемы — исправь: $($prev.gate.reasons -join '; ')`n" }
    if ($prev.review -and $prev.review.verdict -eq 'ПРАВКИ') { $retry += "Ревьюер нашёл проблемы — исправь их:`n$($prev.review.text)`n" }
}
$allowedList = ($task.Allowed -join ', ')
$testCmd = if ($task.Test) { $task.Test } else { $cfg.testCommand }
$roleBrief = if ($role) { "`n# ТВОЯ РОЛЬ: $($role.id) (отдел: $($role.dept))`n$($role.does). Делай только это.`n" } else { '' }
if ($role -and $role.dept -in @('design', 'frontend', 'backend')) {
    $qr0 = Read-Utf8File (Join-Path $Root "quality\$($role.dept).md")
    if ($qr0) { $roleBrief += "`n# ПРАВИЛА КАЧЕСТВА ОТДЕЛА (тебя проверит строгий критик, проходной балл 7/10)`n$qr0`n" }
}
$prompt = @"
$agents
$roleBrief
# УРОКИ ПРОШЛЫХ ОШИБОК (обязательны)
$rules
$retry
# ТВОЁ ТЗ
Разрешено менять только: $allowedList
Команда проверки: $testCmd

$($task.Text)
"@
$promptFile = Join-Path $runDir 'prompt.md'
Write-Utf8File $promptFile $prompt

# --- 3. Запуск исполнителя --------------------------------------------------
$log = Join-Path $runDir 'worker.log'
$errLog = Join-Path $runDir 'worker.err.log'
$timeoutMin = if ($task.Timeout -gt 0) { $task.Timeout } else { [int]$cfg.defaultTimeoutMin }
$envBackup = @{}
function Set-TempEnv($name, $value) { $envBackup[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $value) }

switch ($eng.type) {
    'claude-omniroute' {
        $ev = Read-EnvLocal
        if (-not $ev.OMNIROUTE_API_KEY) { throw "Нет OMNIROUTE_API_KEY в .env.local набора." }
        $exe = (Get-Command claude -ErrorAction Stop).Source
        # Исполнитель НЕ использует подписку: --bare игнорирует вход OAuth, запросы идут в OmniRoute.
        Set-TempEnv 'ANTHROPIC_BASE_URL' $ev.OMNIROUTE_URL
        Set-TempEnv 'ANTHROPIC_API_KEY' $ev.OMNIROUTE_API_KEY
        Set-TempEnv 'ANTHROPIC_AUTH_TOKEN' $ev.OMNIROUTE_API_KEY
        Set-TempEnv 'ANTHROPIC_MODEL' $eng.model
        Set-TempEnv 'ANTHROPIC_DEFAULT_OPUS_MODEL' $eng.model
        Set-TempEnv 'ANTHROPIC_DEFAULT_SONNET_MODEL' $eng.model
        Set-TempEnv 'ANTHROPIC_DEFAULT_HAIKU_MODEL' $(if ($eng.fallbackModel) { $eng.fallbackModel } else { $eng.model })
        Set-TempEnv 'CLAUDE_CONFIG_DIR' (Join-Path $env:LOCALAPPDATA 'claude-kit-worker')
        Set-TempEnv 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC' '1'
        Set-TempEnv 'DISABLE_AUTOUPDATER' '1'
        $argsList = @('-p', '--bare', '--model', "`"$($eng.model)`"",
            '--permission-mode', 'acceptEdits',
            '--allowedTools', 'Read', 'Edit', 'Write', 'Glob', 'Grep', 'Bash',
            '--no-session-persistence', '--output-format', 'text')
        if ($eng.fallbackModel) { $argsList += @('--fallback-model', "`"$($eng.fallbackModel)`"") }
    }
    'claude-sub' {
        # Исполнитель на ПОДПИСКЕ Claude (тратит лимиты!): только по решению тимлида, когда бесплатные не справились.
        $exe = (Get-Command claude -ErrorAction Stop).Source
        foreach ($v in 'ANTHROPIC_BASE_URL', 'ANTHROPIC_API_KEY', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_MODEL',
            'ANTHROPIC_DEFAULT_OPUS_MODEL', 'ANTHROPIC_DEFAULT_SONNET_MODEL', 'ANTHROPIC_DEFAULT_HAIKU_MODEL', 'CLAUDE_CONFIG_DIR') { Set-TempEnv $v $null }
        $argsList = @('-p', '--model', $eng.model, '--permission-mode', 'acceptEdits',
            '--allowedTools', 'Read', 'Edit', 'Write', 'Glob', 'Grep', 'Bash',
            '--no-session-persistence', '--output-format', 'text')
    }
    'codex' {
        $exe = (Get-Command codex -ErrorAction Stop).Source
        $argsList = @('exec', '-C', "`"$wt`"", '-s', 'workspace-write', '-c', 'approval_policy=never',
            '--skip-git-repo-check', '--ephemeral', '-o', "`"$(Join-Path $runDir 'last-message.txt')`"")
        if ($eng.model) { $argsList += @('-m', $eng.model) }
        if ($eng.effort) { $argsList += @('-c', "model_reasoning_effort=$($eng.effort)") }
        $argsList += @('-c', 'suppress_unstable_features_warning=true')
        $argsList += '-'
    }
    'command' {
        # Любой CLI-агент. Промпт приходит в stdin, а {promptFile} в команде заменяется на путь к файлу с ТЗ
        # (длинное ТЗ не влезает в командную строку Windows). Пример: "opencode run \"Выполни задачу из файла {promptFile}\""
        $exe = 'cmd.exe'
        $cmdLine = $eng.command.Replace('{promptFile}', $promptFile).Replace('{worktree}', $wt)
        $argsList = @('/d', '/s', '/c', "`"$cmdLine`"")
    }
    default { throw "Неизвестный тип engine: $($eng.type)" }
}

$workerExit = $null
$timedOut = $false; $stalled = $false; $looping = $false
try {
    $p = Start-Process -FilePath $exe -ArgumentList $argsList -WorkingDirectory $wt -NoNewWindow -PassThru `
        -RedirectStandardInput $promptFile -RedirectStandardOutput $log -RedirectStandardError $errLog
    $null = $p.Handle
    # Пожарный следит за исполнителем: таймаут, застой (нет изменений), зацикливание (повтор строк)
    $ff = $cfg.firefighter
    $stallSec = if ($ff -and $ff.stallMin) { [int]$ff.stallMin * 60 } else { 480 }
    $deadline = (Get-Date).AddMinutes($timeoutMin)
    $lastSig = ''; $lastChange = Get-Date
    while (-not $p.WaitForExit(10000)) {
        if ((Get-Date) -gt $deadline) { Stop-ProcessTree $p.Id; $timedOut = $true; break }
        $logLen = if (Test-Path $log) { (Get-Item $log).Length } else { 0 }
        $errLen = if (Test-Path $errLog) { (Get-Item $errLog).Length } else { 0 }
        $sig = "$logLen|$errLen|" + ((Invoke-Git -C $wt status --porcelain) -join ';')
        if ($sig -ne $lastSig) { $lastSig = $sig; $lastChange = Get-Date }
        elseif (((Get-Date) - $lastChange).TotalSeconds -gt $stallSec) { Stop-ProcessTree $p.Id; $stalled = $true; break }
        $tail = @(Get-Content $log -Tail 80 -ErrorAction SilentlyContinue | Where-Object { $_.Trim().Length -gt 12 })
        $top = $tail | Group-Object | Sort-Object Count -Descending | Select-Object -First 1
        if ($top -and $top.Count -ge 25) { Stop-ProcessTree $p.Id; $looping = $true; break }
    }
    if (-not ($timedOut -or $stalled -or $looping)) { $p.WaitForExit(); $workerExit = $p.ExitCode }
}
finally {
    foreach ($k in $envBackup.Keys) { [Environment]::SetEnvironmentVariable($k, $envBackup[$k]) }
}

# --- 4. Фиксируем изменения в ветке -----------------------------------------
Remove-SharedLinks $wt
Invoke-Git -C $wt add -A 2>&1 | Out-Null
Add-SharedLinks $Root $wt
Invoke-Git -C $wt -c user.name="kit-worker" -c user.email="worker@localhost" commit -q -m "$Id ($engineName, попытка $attempt): $($task.Title)" 2>&1 | Out-Null
$changed = @(Invoke-Git -C $wt diff --name-only "$main...HEAD" 2>$null | Where-Object { $_ })

# --- 5. Проверка: рамки файлов и тесты --------------------------------------
$violations = @()
if ($task.Allowed.Count -gt 0) { $violations = @($changed | Where-Object { -not (Test-AllowedFile $_ $task.Allowed) }) }
# Защищённые файлы (приёмочные тесты тимлида, контракт OpenAPI, сгенерированные типы): исполнитель не имеет права их менять.
# Менять может только задача critical (её делает Claude). Идея: swingerman/atdd — «тесты пишет тимлид, исполнитель их только проходит».
if (-not $task.Critical -and $cfg.protectedPaths) {
    $violations += @($changed | Where-Object { (Test-AllowedFile $_ @($cfg.protectedPaths)) -and $_ -notin $violations })
}
$testLog = Join-Path $runDir 'test.log'
$testExit = $null
if ($changed.Count -gt 0 -and $testCmd) { $testExit = Invoke-ShellCommand $testCmd $wt $testLog 900 }
# Приёмочный тест тимлида для ЭТОЙ задачи (tests/acceptance/<Id>.accept.*) — обязан пройти
$accExit = $null
if ($changed.Count -gt 0) {
    $accLog = Join-Path $runDir 'acceptance.log'
    $accExit = Invoke-Acceptance $wt $cfg @($Id) $accLog
    if ($accExit -ne $null) {
        Add-Content -Path $testLog -Value ("`n===== ПРИЁМОЧНЫЙ ТЕСТ ТИМЛИДА ($Id) =====`n" + (Read-Utf8File $accLog)) -Encoding UTF8
        if ($accExit -ne 0 -and ($testExit -eq $null -or $testExit -eq 0)) { $testExit = $accExit; if (-not $testCmd) { $testCmd = 'acceptance' } }
    }
}

$status =
    if ($timedOut) { 'timeout' }
    elseif ($stalled) { 'stalled' }
    elseif ($looping) { 'looping' }
    elseif ($changed.Count -eq 0) { 'no_changes' }
    elseif ($violations.Count -gt 0) { 'scope_violation' }
    elseif ($testCmd -and $testExit -ne 0) { 'failed' }
    else { 'passed' }

# --- 5б. Детерминированный фильтр (идея alibaba/open-code-review): дёшево и до ИИ-ревью ---
$gate = $null
if ($status -eq 'passed') {
    $added = @(Invoke-Git -C $wt diff "$main...HEAD" --unified=0 | Where-Object { $_ -match '^\+' -and $_ -notmatch '^\+\+\+' })
    $reasons = @()
    $sec = $added | Where-Object { $_ -match 'sk-[A-Za-z0-9_\-]{16,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|(api[_-]?key|secret|password|token)\s*[:=]\s*[''"][^''"]{8,}[''"]' } | Select-Object -First 2
    if ($sec) { $reasons += "секрет в коде: $(($sec -join ' | ').Substring(0, [Math]::Min(160, ($sec -join ' | ').Length)))" }
    $stub = $added | Where-Object { $_ -match '\bTODO\b|\bFIXME\b|not implemented|NotImplementedError|^\+\s*pass\s*$' } | Select-Object -First 2
    if ($stub) { $reasons += "заглушка: $(($stub -join ' | ').Substring(0, [Math]::Min(160, ($stub -join ' | ').Length)))" }
    $loc = $added | Where-Object { $_ -match '[A-Za-z]:\\\\?Users\\|/home/[a-z]+/' } | Select-Object -First 1
    if ($loc) { $reasons += "путь к чужому компьютеру: $loc" }
    # Идеи ECC (check-console-log, silent-failure-hunter): отладочный вывод и проглоченные ошибки — брак
    $srcAdded = @(Invoke-Git -C $wt diff "$main...HEAD" --unified=0 -- . ':(exclude)tests/**' ':(exclude)scripts/**' ':(exclude)*.test.*' ':(exclude)*.spec.*' | Where-Object { $_ -match '^\+' -and $_ -notmatch '^\+\+\+' })
    $dbg = $srcAdded | Where-Object { $_ -match '(^|[^\w.])console\.(log|debug)\s*\(|(^|[^\w.])debugger\s*;?\s*$' } | Select-Object -First 2
    if ($dbg) { $reasons += "отладочный вывод в коде (console.log/debugger): $(($dbg -join ' | ').Substring(0, [Math]::Min(160, ($dbg -join ' | ').Length)))" }
    $swallow = $srcAdded | Where-Object { $_ -match 'catch\s*(\([^)]*\))?\s*\{\s*\}|\.catch\(\s*\(?\s*\w*\s*\)?\s*=>\s*(\{\s*\}|null|undefined)\s*\)|except[^:]*:\s*pass\s*$' } | Select-Object -First 2
    if ($swallow) { $reasons += "ошибка проглочена молча (пустой catch): $(($swallow -join ' | ').Substring(0, [Math]::Min(160, ($swallow -join ' | ').Length)))" }
    $maxAdd = if ($cfg.gate -and $cfg.gate.maxAddedLines) { [int]$cfg.gate.maxAddedLines } else { 400 }
    if ($added.Count -gt $maxAdd) { $reasons += "слишком большое изменение: $($added.Count) строк (лимит $maxAdd) — задачу надо дробить" }
    # Качество тестов (идеи goldbergyoni / agentic-playwright): тест, который ничего не проверяет, — брак
    $testFiles = @($changed | Where-Object { $_ -match '(\.|_|/)(test|spec)s?\.|(^|/)tests?/' })
    foreach ($tf in $testFiles) {
        $body = Read-Utf8File (Join-Path $wt $tf)
        if ($body -match '\.only\s*\(|\bfit\s*\(|\bfdescribe\s*\(') { $reasons += "тест ${tf}: оставлен .only — остальные тесты не запускаются" }
        if ($body -match '\b(it|test|t|describe)\.(skip|todo)\s*\(|\bxit\s*\(|@pytest\.mark\.skip') { $reasons += "тест ${tf}: пропущенные тесты (.skip/.todo)" }
        if ($body -match 'expect\(\s*(true|1)\s*\)\.(toBe|toEqual)\(\s*(true|1)\s*\)|assert\s+True\b|assert(\.ok)?\(\s*true\s*\)') { $reasons += "тест ${tf}: пустая проверка (expect(true)/assert True)" }
        $cases = ([regex]::Matches($body, '(?m)(^|[^\w.])(it|test|t)(\.only)?\s*\(\s*[''"`]|def test_')).Count
        $code = (($body -split "`n") | Where-Object { $_ -notmatch 'require\s*\(|^\s*import\s|^\s*from\s+\S+\s+import' }) -join "`n"
        $asserts = ([regex]::Matches($code, '\bexpect\s*\(|\bassert\b|\.should\b|\b\w+\.(equal|strictEqual|deepEqual|deepStrictEqual|notEqual|ok|throws|rejects|match|is|true|false)\s*\(|pytest\.raises')).Count
        if ($cases -gt 0 -and $asserts -lt $cases) { $reasons += "тест ${tf}: $cases тестов, но только $asserts проверок — есть тесты без assert" }
    }
    if ($reasons.Count -gt 0) { $status = 'gate_failed'; $gate = [pscustomobject]@{ reasons = $reasons } }
}

# --- 5в. Мутационное тестирование (Stryker) — «кто проверяет тесты»: только если включено ---
if ($status -eq 'passed' -and $cfg.mutation -and $cfg.mutation.enabled -and ($task.Critical -or -not $cfg.mutation.onlyCritical)) {
    $srcFiles = @($changed | Where-Object { $_ -notmatch '(\.|_|/)(test|spec)s?\.|(^|/)tests?/' -and $_ -match '\.(js|ts|jsx|tsx|mjs|cjs)$' })
    if ($srcFiles.Count -gt 0) {
        $mcmd = $cfg.mutation.command.Replace('{files}', ($srcFiles -join ','))
        $mlog = Join-Path $runDir 'mutation.log'
        $mexit = Invoke-ShellCommand $mcmd $wt $mlog 900
        if ($mexit -ne 0) { $status = 'gate_failed'; $gate = [pscustomobject]@{ reasons = @("мутационный тест: тесты не ловят изменения кода (score ниже порога) — см. runs/$Id/mutation.log`n$(Get-Tail $mlog 15)") } }
    }
}

# --- 6. Бесплатное перекрёстное ревью (идея из omnigent: ревьюер другого производителя) ---
$review = $null
# Важные задачи (critical) бесплатный ревьюер не проверяет: их утверждает только Claude (шаг 7)
if ($status -eq 'passed' -and $cfg.review -and $cfg.review.enabled -and $task.Role -ne 'tests' -and -not $task.Critical) {
    $workerModel = if ($eng.model) { "$($eng.model)" } else { $engineName }
    $workerVendor = ($workerModel -split '/')[0]
    $reviewModels = @($cfg.review.models | Where-Object { ($_ -split '/')[0] -ne $workerVendor })
    if ($reviewModels.Count -eq 0) { $reviewModels = @($cfg.review.models) }
    # Работу Codex проверяет только Claude (тимлид отвечает за его код): бесплатные ревьюеры пропускаются → ветка Haiku ниже
    if ($eng.type -eq 'codex' -and $cfg.claudeFallback -and $cfg.claudeFallback.enabled) { $reviewModels = @() }
    $diff = (Invoke-Git -C $wt diff "$main...HEAD") -join "`n"
    if ($diff.Length -gt 14000) { $diff = $diff.Substring(0, 14000) + "`n...(обрезано)" }
    $revPrompt = @"
Ты строгий ревьюер. Проверь, что дифф выполняет ТЗ и не делает лишнего. Тесты уже прошли.
Ответь СТРОГО в формате:
ВЕРДИКТ: OK или ПРАВКИ
ПРИЧИНЫ: (только если ПРАВКИ) до 5 пунктов, каждый так:
1. файл — что именно не так
   КОД: `одна строка кода из диффа ДОСЛОВНО, которая доказывает проблему`
Причина без строки КОД или с выдуманной строкой отбрасывается скриптом автоматически.
Ставь ПРАВКИ только за реальные проблемы: нарушение контракта/ТЗ, лишние функции, баг, захардкоженный секрет, заглушка TODO.
НЕ причины (за них ПРАВКИ ставить нельзя): стиль, отступы, пробелы; лишний атрибут или тег, который ТЗ не запрещает; «можно лучше»; файлы — их уже проверил скрипт.
Разрешённые файлы: $(@($task.Allowed) -join ', '). Изменены: $(@($changed) -join ', ').
«Нет проверки X» — только если X нет НИГДЕ, включая подключаемые модули (они могли быть сделаны в прошлых задачах). Не уверен, как поведёт себя код (например, приведение типов в JS), — это не причина: тесты уже прошли.
$(if ($qr0) { "Исполнитель ОБЯЗАН выполнять и правила качества отдела (ниже). Что они требуют (aria-label, novalidate, токены цветов и т. п.) — не «лишнее».`n`n# ПРАВИЛА КАЧЕСТВА ОТДЕЛА`n$qr0`n" })
# ТЗ
$($task.Text)

# ДИФФ
$diff
"@
    $ev2 = Read-EnvLocal
    $hdr = @{ 'x-api-key' = $ev2.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev2.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' }
    foreach ($rm in $reviewModels) {
        try {
            $body = @{ model = $rm; max_tokens = 1500; messages = @(@{ role = 'user'; content = $revPrompt }) } | ConvertTo-Json -Depth 4
            $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev2.OMNIROUTE_URL)/v1/messages" -Headers $hdr `
                -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 120
            $rj = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
            $rt = (($rj.content | Where-Object { $_.type -eq 'text' }).text -join "`n").Trim()
            if ($rt -match 'ВЕРДИКТ[\s:*]*(OK|ПРАВКИ)') { $review = [pscustomobject]@{ model = $rm; verdict = $Matches[1]; text = $rt.Substring(0, [Math]::Min(1500, $rt.Length)) }; break }
        } catch { continue }
    }
    # Все бесплатные ревьюеры молчат (лимиты) → ревью делает Claude Haiku
    if (-not $review -and $cfg.claudeFallback -and $cfg.claudeFallback.enabled) {
        $rvFile = Join-Path $runDir 'review-prompt.md'; Write-Utf8File $rvFile $revPrompt
        $cl = (Get-Command claude -ErrorAction SilentlyContinue).Source
        if ($cl) {
            $rvOut = Join-Path $runDir 'review-claude.txt'
            $rp = Start-Process -FilePath $cl -ArgumentList @('-p', '--model', $cfg.claudeFallback.reviewModel, '--output-format', 'text', '--no-session-persistence') `
                -WorkingDirectory $wt -NoNewWindow -PassThru -RedirectStandardInput $rvFile -RedirectStandardOutput $rvOut -RedirectStandardError "$rvOut.err"
            $null = $rp.Handle
            if ($rp.WaitForExit(300000)) { $rt = Read-Utf8File $rvOut; if ($rt -match 'ВЕРДИКТ[\s:*]*(OK|ПРАВКИ)') { $review = [pscustomobject]@{ model = "claude-$($cfg.claudeFallback.reviewModel)"; verdict = $Matches[1]; text = $rt.Substring(0, [Math]::Min(1500, $rt.Length)) } } }
            else { Stop-ProcessTree $rp.Id }
        }
    }
    # Репетиция 3, F19: ревьюер выдумал 5 причин («нет trim», хотя trim в validate.js), вторая модель их подтвердила.
    # 1) Скрипт сам отбрасывает причины без дословной строки кода (КОД:), которой нет в коде.
    $corpus = Get-CodeCorpus $wt $changed
    if ($review -and $review.verdict -eq 'ПРАВКИ' -and $review.model -notlike 'claude-*') {
        $reasons = @(Get-ReviewReasons $review.text "$diff`n$corpus")
        $proven = @($reasons | Where-Object { $_.proven })
        if ($proven.Count -eq 0) {
            $review = [pscustomobject]@{ model = "$($review.model) → без доказательств"; verdict = 'OK'; unproven = $true
                text = "Отказ $($review.model) отброшен: ни одна из $($reasons.Count) причин не привела строку из кода (F19).`n" + $review.text.Substring(0, [Math]::Min(800, $review.text.Length)) }
        } elseif ($proven.Count -lt $reasons.Count) {
            $review.text = "ВЕРДИКТ: ПРАВКИ`nПРИЧИНЫ (отброшено без доказательства: $($reasons.Count - $proven.Count)):`n" + (($proven | ForEach-Object { $_.text }) -join "`n")
        }
    }
    # 2) Второе мнение (идея Refute-or-Promote): отказ бесплатного ревьюера проверяет модель другого производителя.
    # Проверяющий видит ПОЛНЫЙ код (с подключаемыми модулями), а не только дифф, и подтверждение засчитывается,
    # только если он привёл настоящую строку кода с багом. Опровергла или подтвердила без доказательства → задача проходит (с пометкой).
    if ($review -and $review.verdict -eq 'ПРАВКИ' -and $review.model -notlike 'claude-*') {
        $firstVendor = (($review.model -split ' ')[0] -split '/')[0]
        $checkers = @($reviewModels | Where-Object { ($_ -split '/')[0] -ne $firstVendor })
        $verPrompt = @"
Другой ревьюер отклонил код. Проверь каждую его причину ПО КОДУ НИЖЕ (полный текст файлов, включая подключаемые модули) и по ТЗ.
Тесты и приёмочные тесты уже ПРОШЛИ: причина «сценарий из ТЗ не работает» ложна, если этот сценарий есть в тестах.
«Нет X» ложно, если X есть в любом из файлов ниже.
Ответь СТРОГО в формате:
ИТОГ: ПОДТВЕРЖДАЮ (хотя бы одна причина — реальный баг или прямое нарушение запрета/контракта из ТЗ) или ОПРОВЕРГАЮ (все причины ложные, про стиль, отступы, «лишний» атрибут, который ТЗ не запрещает, или про файлы)
Затем по строке на каждую причину:
N: ВЕРНО/ЛОЖНО/МЕЛОЧЬ — почему
   КОД: `дословная строка кода, где баг` (обязательно для ВЕРНО; без неё ВЕРНО не засчитывается)
Разрешённые файлы: $(@($task.Allowed) -join ', ') — их изменение не нарушение.

# ПРИЧИНЫ ОТКАЗА
$($review.text)

# ТЗ
$($task.Text)

# КОД
$corpus

# ДИФФ
$diff
"@
        foreach ($cm in $checkers) {
            try {
                $body = @{ model = $cm; max_tokens = 1500; messages = @(@{ role = 'user'; content = $verPrompt }) } | ConvertTo-Json -Depth 4
                $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev2.OMNIROUTE_URL)/v1/messages" -Headers $hdr `
                    -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 120
                $rj = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
                $vt = (($rj.content | Where-Object { $_.type -eq 'text' }).text -join "`n").Trim()
                if ($vt -match 'ИТОГ[\s:*]*(ПОДТВЕРЖДАЮ|ОПРОВЕРГАЮ)') {
                    $verdictWord = $Matches[1]
                    # ВЕРНО засчитывается, только если рядом настоящая строка кода
                    $trueProof = @([regex]::Matches($vt, '(?<!НЕ)ВЕРНО[^\r\n]*?(?:\r?\n[ \t]*)?КОД[ \t:*]*([^\r\n]+)') | Where-Object { Test-QuoteInCode $_.Groups[1].Value "$diff`n$corpus" })
                    if ($verdictWord -eq 'ОПРОВЕРГАЮ') {
                        $review = [pscustomobject]@{ model = "$($review.model) → опроверг $cm"; verdict = 'OK'; text = "Отказ $($review.model) опровергнут ($cm):`n" + $vt.Substring(0, [Math]::Min(1200, $vt.Length)) }
                    } elseif ($trueProof.Count -eq 0) {
                        $review = [pscustomobject]@{ model = "$($review.model) → $cm без доказательств"; verdict = 'OK'; unproven = $true
                            text = "Отказ $($review.model) «подтвердил» $cm, но не привёл ни одной настоящей строки кода с багом (F19) — не блокирует, тимлиду проверить при слиянии.`n" + $review.text.Substring(0, [Math]::Min(1000, $review.text.Length)) }
                    } else { $review.text += "`n(подтвердил ${cm}: " + (($trueProof | ForEach-Object { $_.Groups[1].Value.Trim() }) -join ' | ') + ")" }
                    break
                }
            } catch { continue }
        }
    }
    if ($review -and $review.verdict -eq 'ПРАВКИ' -and $cfg.review.blocking) { $status = 'review_failed' }
}

# --- 6в. Критик качества отдела (design/frontend/backend): авто-проверки + бесплатная модель по рубрике ---
$quality = $null
$dept = if ($role) { $role.dept } else { $null }
if ($status -eq 'passed' -and $cfg.quality -and $cfg.quality.enabled -and $dept -in @('design', 'frontend', 'backend')) {
    $rubricPath = Join-Path $Root "quality\$dept.md"
    $files = @($changed | Where-Object { Test-Path (Join-Path $wt $_) })
    $content = ($files | ForEach-Object { "### $_`n" + (Read-Utf8File (Join-Path $wt $_)) }) -join "`n"
    $hits = @()
    if ($dept -in @('design', 'frontend')) {
        if ($content -match 'linear-gradient\([^)]*(purple|violet|#8b5cf6|#7c3aed|#a855f7|#6366f1)[^)]*(blue|#3b82f6|#2563eb|#06b6d4)') { $hits += 'фиолетово-синий градиент (признак ИИ-шаблона)' }
        if ($content -match 'transition:\s*all') { $hits += 'transition: all (анимировать только transform/opacity)' }
        if ($content -match 'overflow-x:\s*hidden') { $hits += 'overflow-x: hidden (нужно clip)' }
        if ($content -match '\uD83C[\uDF00-\uDFFF]|\uD83D[\uDC00-\uDEFF]|\uD83E[\uDD00-\uDEFF]') { $hits += 'эмодзи вместо иконок' }
        if ($content -match "font-family:\s*['""]?(Inter|Roboto|Arial)['""]?\s*[,;]") { $hits += 'шрифт по умолчанию (Inter/Roboto/Arial) без осознанного выбора' }
        $raw = @($files | Where-Object { $_ -notmatch 'token|theme|variables|DESIGN\.md' } | ForEach-Object { [regex]::Matches((Read-Utf8File (Join-Path $wt $_)), '(?<![\w-])#[0-9a-fA-F]{3,8}\b').Count } | Measure-Object -Sum).Sum
        if ($raw -gt 2) { $hits += "цвета прописаны напрямую ($raw шт.) — только через токены" }
        if ($content -match '<img(?![^>]*\balt=)[^>]*>') { $hits += '<img> без alt' }
        # находки дизайн-ревью репетиции 26.11.2026
        if ($content -match '<head[\s>]' -and $content -notmatch '<link[^>]*rel=["'']?(shortcut )?icon') { $hits += 'нет favicon: 404 в консоли (нужен <link rel="icon">, можно data:,)' }
        if ($content -match '<form(?![^>]*\baria-label)[^>]*>') { $hits += '<form> без aria-label (скринридер не объявит форму)' }
        if ($content -match '<form(?![^>]*\bnovalidate)[^>]*>' -and $content -match '\b(required|min=|max=|pattern=)') { $hits += 'ошибки ввода показывает браузер своими пузырями: нужен novalidate и вывод в свой блок ошибок' }
    }
    if ($dept -eq 'backend') {
        if ($content -match '\.stack\b[^;\n]*(res\.|send|json)|traceback\.format_exc\(\)') { $hits += 'стек-трейс уходит наружу' }
        if ($content -match "origin:\s*['""]\*['""]|allow_origins=\[['""]\*['""]\]") { $hits += 'CORS: *' }
        if ($content -match "(SELECT|INSERT|UPDATE|DELETE)[^`"'\n]*[`"']\s*\+\s*\w|f[`"'][^`"']*(SELECT|INSERT|UPDATE|DELETE)[^`"']*\{") { $hits += 'SQL склеивается со вводом — риск инъекции' }
    }
    $rubric = Read-Utf8File $rubricPath
    $qModels = @($cfg.quality.models)
    $qPrompt = "Ты строгий критик отдела '$dept'. Оцени изменения ТОЛЬКО по рубрике ниже. ТЗ и контракт ВАЖНЕЕ рубрики: пункт рубрики, который противоречит ТЗ/контракту (пути, коды ответов, формат ошибок) или выходит за рамки задачи (вход/права, которых нет в ТЗ), — не замечание и оценку не снижает. Исполнитель не может менять контракт.`nАвтопроверки нашли: $(if ($hits) { $hits -join '; ' } else { 'ничего' }).`nОтвет строго:`nОЦЕНКА: N/10`nЗАМЕЧАНИЯ: до 6 конкретных пунктов (файл, что исправить, как именно)`n`n# РУБРИКА`n$rubric`n`n# ТЗ`n$($task.Text)`n`n# ИЗМЕНЁННЫЕ ФАЙЛЫ`n$($content.Substring(0, [Math]::Min(16000, $content.Length)))"
    # Модели по очереди; ответ без ОЦЕНКИ — как молчание (репетиция 3: groq промолчал, проверка пропущена).
    # Одна модель — лотерея: тот же файл получал от 1 до 8. Берём 2 оценки; разошлись на 3+ — третью; итог — медиана.
    $qr = $null; $score = $null; $votes = @()
    foreach ($qm in $qModels) {
        $qr1 = Invoke-FreeModel -Models @($qm) -Prompt $qPrompt -MaxTokens 2000 -TimeoutSec 120
        if (-not $qr) { $qr = $qr1 }
        if ($qr1 -and $qr1.text -match 'ОЦЕНКА[\s:*]*(\d+)') {
            $votes += [pscustomobject]@{ s = [int]$Matches[1]; r = $qr1 }
            if ($votes.Count -ge 3 -or ($votes.Count -eq 2 -and [Math]::Abs($votes[0].s - $votes[1].s) -lt 3)) { break }
        }
    }
    if ($votes.Count) {
        $sorted = @($votes | Sort-Object s)
        $mid = $sorted[[int][Math]::Floor(($sorted.Count - 1) / 2)]   # при двух — меньшая (строже)
        $score = $mid.s; $qr = [pscustomobject]@{ model = (($votes | ForEach-Object { "$($_.r.model)=$($_.s)" }) -join ', '); text = $mid.r.text }
    }
    $quality = [pscustomobject]@{ dept = $dept; score = $score; autoHits = $hits; model = $(if ($qr) { $qr.model }); text = $(if ($qr) { $qr.text.Substring(0, [Math]::Min(1500, $qr.text.Length)) }) }
    # Критик молчит (все модели недоступны) — не пропускать молча: пометка в result.json и в строке итога (репетиция 2)
    if ($score -eq $null) { $quality | Add-Member -NotePropertyName silent -NotePropertyValue $true; if (-not $quality.text) { $quality.text = 'критик не ответил: все модели качества молчат — качество НЕ проверено, посмотри сам' } }
    $pass = if ($cfg.quality.passScore) { [int]$cfg.quality.passScore } else { 7 }
    # Refute-or-Promote и для критика (репетиция 3, F17): тесты 3/3, а критик выдумывал «гонку» в req.on('end') и т. п.
    # Низкая оценка без автонаходок → модель другого вендора проверяет замечания; все ложные → не провал, пометка.
    if ($score -ne $null -and $score -lt $pass -and $hits.Count -lt 2) {
        $usedV = @($votes | ForEach-Object { ($_.r.model -split '/')[0] })
        $qCheckers = @($qModels | Where-Object { ($_ -split '/')[0] -notin $usedV })
        if (-not $qCheckers) { $qCheckers = @($qModels | Where-Object { $_ -notin @($votes | ForEach-Object { $_.r.model }) }) }
        $qvPrompt = "Критик качества оценил код на $score/10. Тесты (в т. ч. приёмочный тимлида) уже прошли. Проверь КАЖДОЕ замечание по коду и ТЗ.`nОтвет строго:`nИТОГ: ПОДТВЕРЖДАЮ (хотя бы одно замечание — реальный баг, дыра безопасности или прямое нарушение ТЗ) или ОПРОВЕРГАЮ (все замечания ложные, выдуманные, противоречат ТЗ/контракту или про стиль)`nПОЯСНЕНИЕ: по строке на замечание: ВЕРНО/ЛОЖНО/МЕЛОЧЬ и почему`n`n# ЗАМЕЧАНИЯ`n$($qr.text)`n`n# ТЗ`n$($task.Text)`n`n# КОД`n$($content.Substring(0, [Math]::Min(16000, $content.Length)))"
        foreach ($cm in $qCheckers) {
            $vr = Invoke-FreeModel -Models @($cm) -Prompt $qvPrompt -MaxTokens 2000 -TimeoutSec 120
            if ($vr -and $vr.text -match 'ИТОГ[\s:*]*(ПОДТВЕРЖДАЮ|ОПРОВЕРГАЮ)') {
                if ($Matches[1] -eq 'ОПРОВЕРГАЮ') {
                    $quality | Add-Member -NotePropertyName refuted -NotePropertyValue "$($vr.model): $($vr.text.Substring(0, [Math]::Min(800, $vr.text.Length)))"
                    $score = $pass   # замечания опровергнуты — не повод валить рабочий код
                } else { $quality.model += " (подтвердил $($vr.model))" }
                break
            }
        }
    }
    # Предохранитель (репетиция 3, F18): бесплатные критики требуют Problem JSON/422 вопреки ТЗ, даже когда им сказано, что ТЗ важнее.
    # После 2 провалов по одной оценке (тесты, приёмка, ревью проходят) — больше не валим, отдаём замечания тимлиду.
    $qFailsBefore = @(Get-ChildItem $runDir -Directory -Filter 'attempt-*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'result.json' } |
        Where-Object { Test-Path $_ } | Where-Object { (Read-Utf8File $_ | ConvertFrom-Json).status -eq 'quality_failed' }).Count
    if ($score -ne $null -and $score -lt $pass -and $hits.Count -lt 2 -and $qFailsBefore -ge 2) {
        $quality | Add-Member -NotePropertyName advisory -NotePropertyValue "критик валил уже $qFailsBefore раза при рабочих тестах — замечания не блокируют, проверь сам при слиянии"
        $score = $pass
    }
    if ($cfg.quality.blocking -and (($score -ne $null -and $score -lt $pass) -or $hits.Count -ge 2)) { $status = 'quality_failed' }
}

# --- 7. Утверждающий — Claude (подписка), только для задач critical: yes. Всё важное утверждает только Claude ---
$approval = $null
if ($status -eq 'passed' -and $task.Critical -and $cfg.approve) {
    $apModel = if ($cfg.approve.model) { $cfg.approve.model } else { 'sonnet' }
    $diffA = (Invoke-Git -C $wt diff "$main...HEAD") -join "`n"
    if ($diffA.Length -gt 30000) { $diffA = $diffA.Substring(0, 30000) + "`n...(обрезано, остальное читай в файлах рабочей папки)" }
    $apPrompt = @"
Ты — утверждающий тимлида. Задача ВАЖНАЯ (critical). Тесты прошли. Проверь строго: выполнены ли ВСЕ сценарии ТЗ,
соблюдён ли контракт (docs/openapi.yaml, docs/ARCHITECTURE.md), нет ли багов, дыр безопасности, лишнего кода.
Можешь читать файлы проекта в текущей папке. Ничего не меняй.
Ответь строго:
ВЕРДИКТ: OK или ПРАВКИ
ПРИЧИНЫ: (если ПРАВКИ) до 6 пунктов — файл, что не так, как исправить

# ТЗ
$($task.Text)

# ДИФФ
$diffA
"@
    $apFile = Join-Path $runDir 'approve-prompt.md'; Write-Utf8File $apFile $apPrompt
    $apOut = Join-Path $runDir 'approve.txt'
    $cl = (Get-Command claude -ErrorAction SilentlyContinue).Source
    if ($cl) {
        # Подписка Claude: убираем переменные OmniRoute, если они остались в окружении
        $saved = @{}; foreach ($v in 'ANTHROPIC_BASE_URL', 'ANTHROPIC_API_KEY', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_MODEL', 'CLAUDE_CONFIG_DIR') { $saved[$v] = [Environment]::GetEnvironmentVariable($v); [Environment]::SetEnvironmentVariable($v, $null) }
        $ap = Start-Process -FilePath $cl -ArgumentList @('-p', '--model', $apModel, '--output-format', 'text', '--no-session-persistence', '--allowedTools', 'Read,Grep,Glob') `
            -WorkingDirectory $wt -NoNewWindow -PassThru -RedirectStandardInput $apFile -RedirectStandardOutput $apOut -RedirectStandardError (Join-Path $runDir 'approve.err.log')
        $null = $ap.Handle
        foreach ($v in $saved.Keys) { [Environment]::SetEnvironmentVariable($v, $saved[$v]) }
        if ($ap.WaitForExit(900000)) {
            $at = Read-Utf8File $apOut
            if ($at -match 'ВЕРДИКТ[\s:*]*(OK|ПРАВКИ)') { $approval = [pscustomobject]@{ by = "claude-$apModel"; verdict = $Matches[1]; text = $at.Substring(0, [Math]::Min(2000, $at.Length)) } }
        } else { Stop-ProcessTree $ap.Id }
        if ($approval -and $approval.verdict -eq 'ПРАВКИ') { $status = 'review_failed'; $review = [pscustomobject]@{ model = "claude-$apModel"; verdict = 'ПРАВКИ'; text = $approval.text } }
        if (-not $approval) { $status = 'review_failed'; $review = [pscustomobject]@{ model = "claude-$apModel"; verdict = 'ПРАВКИ'; text = 'Утверждающий Claude не дал вердикт (лимит или ошибка) — тимлид проверяет вручную' } }
    }
}

# --- 8. Пожарный: ошибки провайдера / застой → карантин движка, задача уйдёт на замену ---
$providerError = $false   # провал из-за провайдера, а не из-за задачи: run-batch не считает его «той же ошибкой»
if ($status -in @('failed', 'no_changes', 'stalled', 'timeout') -and $eng.type -ne 'command') {
    # Коды — целым словом: в репетиции 4 «507» нашлось внутри номера порта 65077, и Codex зря ушёл в карантин
    $pat = if ($cfg.firefighter -and $cfg.firefighter.providerErrorPattern) { $cfg.firefighter.providerErrorPattern } else { '\b429\b|rate.?limit|exhausted|quota|\b50[0-9]\b' }
    $pat = "$pat|model_not_found|usage.?limit|hit your limit"   # usage limit — кончился лимит подписки Codex
    $qMin = if ($cfg.firefighter -and $cfg.firefighter.quarantineMin) { [int]$cfg.firefighter.quarantineMin } else { 15 }
    $evidence = (Get-Tail $errLog 30) + "`n" + (Get-Tail $log 30)
    # Лимит исчерпан (а не разовый сбой) — карантин надолго, иначе через 15 минут волна снова отдаст модели задачу
    if ($evidence -match $script:LimitPattern) { $qMin = if ($cfg.firefighter -and $cfg.firefighter.limitQuarantineMin) { [int]$cfg.firefighter.limitQuarantineMin } else { 120 } }
    if ($status -eq 'stalled') { Set-Quarantine $Root $engineName $qMin "${Id}: застой исполнителя"; $providerError = $true }
    elseif ($evidence -match $pat) { Set-Quarantine $Root $engineName $qMin "${Id}: ошибка провайдера ($($Matches[0]))"; $providerError = $true }
}

$summary = ''
$wl = Read-Utf8File $log
$sm = [regex]::Match($wl, '(?s)СВОДКА.*$')
if ($sm.Success) { $summary = $sm.Value.Substring(0, [Math]::Min(1500, $sm.Value.Length)) }
elseif ($eng.type -eq 'codex') { $summary = (Read-Utf8File (Join-Path $runDir 'last-message.txt')) }

$result = [pscustomobject]@{
    id = $Id; title = $task.Title; status = $status; engine = $engineName; attempt = $attempt
    started = $started.ToString('s'); minutes = [Math]::Round(((Get-Date) - $started).TotalMinutes, 1)
    changed = $changed; outOfScope = $violations
    test = $testCmd; testExit = $testExit; testTail = (Get-Tail $testLog 30)
    workerExit = $workerExit; workerSummary = $summary
    workerErrTail = (Get-Tail $errLog 15)
    providerError = $providerError
    review = $review
    approval = $approval
    gate = $gate
    quality = $quality
    agent = $task.Agent
}
Save-TaskResult $Root $Id $result

if ($cfg.pushBranches -and $status -eq 'passed') { Invoke-Git -C $wt push -q -u origin $branch 2>&1 | Out-Null }

if (-not $Quiet) { Write-Output ("{0,-6} {1,-16} {2,-12} файлов: {3}  {4} мин{5}" -f $Id, $status, $engineName, $changed.Count, $result.minutes, $(if ($quality -and $quality.silent) { '  [!] критик качества молчал' } elseif ($quality -and $quality.advisory) { "  [!] критик $($quality.model): замечания — тимлиду" } elseif ($quality -and $quality.refuted) { '  [~] замечания критика опровергнуты' } elseif ($review -and $review.unproven) { '  [!] отказ ревьюера без доказательств — тимлиду' } else { '' })) }
