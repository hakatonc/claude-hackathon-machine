# Общие функции машины. Подключается через: . "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Stop'
$env:GIT_TERMINAL_PROMPT = '0'
$script:KitPath = Split-Path $PSScriptRoot -Parent
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding $false
# Программы, поставленные winget для пользователя (gh, gitleaks, cloudflared, pocketbase…), видны даже в старых окнах
$script:WingetLinks = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
if ((Test-Path $script:WingetLinks) -and $env:Path -notlike "*$script:WingetLinks*") { $env:Path += ";$script:WingetLinks" }

# git пишет служебные сообщения в stderr; в PowerShell 5.1 при Stop это обрывает скрипт.
# Invoke-Git возвращает только stdout, код выхода — в $LASTEXITCODE.
function Invoke-Git {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    # git пишет UTF-8; без этого PowerShell 5.1 читает вывод в кодировке консоли и портит русский текст и символы (₸ → "тВ╕") в диффах для ревью
    $oldEnc = [Console]::OutputEncoding; try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch {}
    try { & git.exe -c core.quotepath=off @args 2>&1 | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" } }
    finally { $ErrorActionPreference = $old; try { [Console]::OutputEncoding = $oldEnc } catch {} }
}

function Write-Utf8File([string]$Path, [string]$Text) {
    $dir = Split-Path $Path -Parent
    if ($dir -and -not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
    [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

function Read-Utf8File([string]$Path) {
    if (-not (Test-Path $Path)) { return '' }
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Get-ProjectRoot([string]$Root) {
    if ($Root) { return (Resolve-Path $Root).Path }
    $top = (Invoke-Git rev-parse --show-toplevel 2>$null)
    if (-not $top) { throw "Запускай из папки проекта (git-репозиторий) или укажи -Root." }
    return (Resolve-Path $top).Path
}

function Get-MachineConfig([string]$Root) {
    $p = Join-Path $Root 'machine.config.json'
    if (-not (Test-Path $p)) { throw "Нет machine.config.json в $Root. Проект создаётся через new-project.ps1." }
    return (Read-Utf8File $p | ConvertFrom-Json)
}

function Read-EnvLocal {
    $vals = @{ OMNIROUTE_URL = 'http://127.0.0.1:20128'; OMNIROUTE_API_KEY = '' }
    foreach ($f in @((Join-Path $script:KitPath '.env.local'))) {
        if (Test-Path $f) {
            foreach ($line in (Read-Utf8File $f) -split "`r?`n") {
                if ($line -match '^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$') { $vals[$Matches[1]] = $Matches[2].Trim('"', "'", ' ') }
            }
        }
    }
    foreach ($k in @('OMNIROUTE_URL', 'OMNIROUTE_API_KEY')) {
        $e = [Environment]::GetEnvironmentVariable($k)
        if ($e) { $vals[$k] = $e }
    }
    return $vals
}

# Разбор ТЗ: шапка между строками '---'
function Get-Task([string]$Root, [string]$Id) {
    $file = Get-ChildItem (Join-Path $Root 'tasks') -Filter "$Id*.md" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "^$([regex]::Escape($Id))([-_. ]|\.md$)" } | Select-Object -First 1
    if (-not $file) { throw "Не найдено ТЗ tasks/$Id*.md" }
    return (ConvertFrom-TaskFile $file.FullName)
}

function ConvertFrom-TaskFile([string]$Path) {
    $text = Read-Utf8File $Path
    $m = [regex]::Match($text, '(?s)^\s*---\s*\r?\n(.*?)\r?\n---\s*\r?\n')
    if (-not $m.Success) { throw "В $Path нет шапки --- ... ---" }
    $h = @{}
    foreach ($line in $m.Groups[1].Value -split "`r?`n") {
        if ($line -match '^\s*([a-zA-Z_]+)\s*:\s*(.*)$') { $h[$Matches[1].ToLower()] = $Matches[2].Trim() }
    }
    $split = { param($v) if (-not $v) { @() } else { @($v.Trim('[', ']') -split '\s*,\s*' | Where-Object { $_ }) } }
    return [pscustomobject]@{
        Id       = $h['id']
        Title    = $h['title']
        Role     = if ($h['role']) { $h['role'] } else { 'implement' }
        Engine   = if ($h['engine']) { $h['engine'] } elseif ($h['agent']) { '' } else { 'free' }
        Agent    = $h['agent']
        Critical = ($h['critical'] -match '^(yes|true|да)$')
        Depends  = & $split $h['depends']
        Allowed  = & $split $h['allowed']
        Test     = $h['test']
        Timeout  = if ($h['timeout']) { [int]$h['timeout'] } else { 0 }
        Path     = $Path
        Text     = $text
    }
}

function Get-AllTasks([string]$Root) {
    $dir = Join-Path $Root 'tasks'
    if (-not (Test-Path $dir)) { return @() }
    return @(Get-ChildItem $dir -Filter 'T*.md' -File | Where-Object { $_.Name -notlike '_*' } |
        Sort-Object Name | ForEach-Object { ConvertFrom-TaskFile $_.FullName } | Where-Object { $_.Id })
}

function Get-RunDir([string]$Root, [string]$Id) { return (Join-Path $Root "runs\$Id") }

function Get-TaskResult([string]$Root, [string]$Id) {
    $p = Join-Path (Get-RunDir $Root $Id) 'result.json'
    if (-not (Test-Path $p)) { return $null }
    try { return (Read-Utf8File $p | ConvertFrom-Json) } catch { return $null }
}

function Save-TaskResult([string]$Root, [string]$Id, $Result) {
    Write-Utf8File (Join-Path (Get-RunDir $Root $Id) 'result.json') ($Result | ConvertTo-Json -Depth 6)
}

function Get-WorktreePath([string]$Root, [string]$Id) {
    $parent = Split-Path $Root -Parent
    $name = Split-Path $Root -Leaf
    return (Join-Path $parent "$name-wt\$Id")
}

# Общие папки зависимостей подключаем в worktree ссылками (без повторной установки)
$script:SharedDirs = @('node_modules', '.venv', 'venv')

function Add-SharedLinks([string]$Root, [string]$Wt) {
    foreach ($d in $script:SharedDirs) {
        $src = Join-Path $Root $d; $dst = Join-Path $Wt $d
        if ((Test-Path $src) -and -not (Test-Path $dst)) {
            cmd /c mklink /J "$dst" "$src" | Out-Null
        }
    }
}

function Remove-SharedLinks([string]$Wt) {
    foreach ($d in $script:SharedDirs) {
        $dst = Join-Path $Wt $d
        if (Test-Path $dst) {
            $item = Get-Item $dst -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { cmd /c rmdir "$dst" | Out-Null }
        }
    }
}

function Remove-TaskWorktree([string]$Root, [string]$Id, [switch]$DeleteBranch) {
    $wt = Get-WorktreePath $Root $Id
    if (Test-Path $wt) {
        Remove-SharedLinks $wt
        Invoke-Git -C $Root worktree remove --force $wt 2>$null | Out-Null
        if (Test-Path $wt) { Remove-SharedLinks $wt; Remove-Item -Recurse -Force $wt -ErrorAction SilentlyContinue }
    }
    Invoke-Git -C $Root worktree prune 2>$null | Out-Null
    if ($DeleteBranch) { Invoke-Git -C $Root branch -D "task/$Id" 2>$null | Out-Null }
}

function ConvertTo-GlobRegex([string]$Glob) {
    $g = $Glob.Trim().Replace('\', '/')
    $rx = [regex]::Escape($g) -replace '\\\*\\\*/', '(.*/)?' -replace '\\\*\\\*', '.*' -replace '\\\*', '[^/]*' -replace '\\\?', '[^/]'
    return "^$rx$"
}

function Test-AllowedFile([string]$File, [string[]]$Allowed) {
    $f = $File.Replace('\', '/')
    foreach ($a in $Allowed) {
        if ($f -match (ConvertTo-GlobRegex $a)) { return $true }
        if ($a.TrimEnd('/').Replace('\', '/') -eq $f) { return $true }
        if ($a.EndsWith('/') -and $f.StartsWith($a.Replace('\', '/'))) { return $true }
    }
    return $false
}

function Get-Tail([string]$Path, [int]$Lines = 40) {
    if (-not (Test-Path $Path)) { return '' }
    return ((Get-Content $Path -Tail $Lines -Encoding UTF8 -ErrorAction SilentlyContinue) -join "`n")
}

# Репетиция 3, F19: ревьюер писал «нет trim», а trim был в соседнем файле validate.js, которого нет в диффе.
# Полный текст изменённых файлов + локальных модулей, которые они подключают (require/import './...'), один уровень.
function Get-CodeCorpus([string]$Wt, [string[]]$Files, [int]$MaxChars = 24000) {
    $seen = [ordered]@{}
    foreach ($f in $Files) { $seen[($f -replace '\\', '/')] = $true }
    foreach ($f in @($seen.Keys)) {
        $p = Join-Path $Wt $f
        if (-not (Test-Path $p -PathType Leaf)) { continue }
        $dir = [IO.Path]::GetDirectoryName(($f -replace '/', '\'))
        foreach ($m in [regex]::Matches((Read-Utf8File $p), "(?:require\(|from\s+)['""](\.{1,2}/[^'""]+)['""]")) {
            $rel = [IO.Path]::GetFullPath((Join-Path (Join-Path $Wt $dir) $m.Groups[1].Value)).Substring(([IO.Path]::GetFullPath($Wt)).TrimEnd('\').Length + 1)
            foreach ($cand in @($rel, "$rel.js", "$rel.mjs", "$rel\index.js")) {
                if (Test-Path (Join-Path $Wt $cand) -PathType Leaf) { $seen[($cand -replace '\\', '/')] = $true; break }
            }
        }
    }
    $out = ''
    foreach ($f in $seen.Keys) {
        $p = Join-Path $Wt $f
        if ((Test-Path $p -PathType Leaf) -and $f -notmatch '\.(png|jpe?g|gif|ico|db|sqlite|woff2?)$') { $out += "`n##### FILE: $f #####`n" + (Read-Utf8File $p) }
    }
    if ($out.Length -gt $MaxChars) { $out = $out.Substring(0, $MaxChars) + "`n...(обрезано)" }
    return $out
}

# Есть ли цитата в коде (без учёта пробелов, кавычек-обёрток и маркеров диффа). Короткие цитаты (<6 знаков) не доказательство.
function Test-QuoteInCode([string]$Quote, [string]$Code) {
    $q = ($Quote.Trim() -replace '^[`"«]+|[`"»]+$', '' -replace '^[+-]\s*', '')
    $norm = { param($s) ($s -replace '\s+', '') }
    $nq = & $norm $q
    if ($nq.Length -lt 6) { return $false }
    return (& $norm $Code).Contains($nq)
}

# Разбор причин ревьюера: «N. ... КОД: `строка`». Возвращает причины с флагом proven.
function Get-ReviewReasons([string]$Text, [string]$Code) {
    $body = if ($Text -match '(?s)ПРИЧИНЫ[\s:*]*(.*)$') { $Matches[1] } else { $Text }
    $parts = [regex]::Split($body, '(?m)^\s*(?=\d+[.)]\s)') | Where-Object { $_ -match '^\s*\d+[.)]\s' }
    foreach ($p in $parts) {
        $quotes = @([regex]::Matches($p, '(?m)КОД[\s:*]*(.+)$') | ForEach-Object { $_.Groups[1].Value.Trim() })
        [pscustomobject]@{ text = $p.Trim(); quotes = $quotes; proven = [bool](@($quotes | Where-Object { Test-QuoteInCode $_ $Code }).Count) }
    }
}

function Invoke-ShellCommand([string]$Command, [string]$WorkDir, [string]$LogPath, [int]$TimeoutSec = 900) {
    $p = Start-Process -FilePath 'cmd.exe' -ArgumentList '/d', '/s', '/c', "`"$Command`"" -WorkingDirectory $WorkDir `
        -RedirectStandardOutput $LogPath -RedirectStandardError "$LogPath.err" -NoNewWindow -PassThru
    $null = $p.Handle  # без этого ExitCode в PowerShell 5.1 бывает пустым
    if (-not $p.WaitForExit($TimeoutSec * 1000)) { Stop-ProcessTree $p.Id; return 124 }
    $p.WaitForExit()
    if (Test-Path "$LogPath.err") { Add-Content -Path $LogPath -Value (Get-Content "$LogPath.err" -Raw -ErrorAction SilentlyContinue); Remove-Item "$LogPath.err" -Force }
    return $p.ExitCode
}

# --- Вызов бесплатной модели через OmniRoute с перебором запасных ---------------
function Invoke-FreeModel([string[]]$Models, [string]$Prompt, [string]$System = '', [int]$MaxTokens = 2000, [int]$TimeoutSec = 120) {
    $ev = Read-EnvLocal
    $hdr = @{ 'x-api-key' = $ev.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' }
    foreach ($m in $Models) {
        try {
            $b = @{ model = $m; max_tokens = $MaxTokens; messages = @(@{ role = 'user'; content = $Prompt }) }
            if ($System) { $b.system = $System }
            $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev.OMNIROUTE_URL)/v1/messages" -Headers $hdr `
                -Body ([Text.Encoding]::UTF8.GetBytes(($b | ConvertTo-Json -Depth 5))) -ContentType 'application/json' -TimeoutSec $TimeoutSec
            $r = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
            $t = (($r.content | Where-Object { $_.type -eq 'text' }).text -join "`n").Trim()
            # OmniRoute отдаёт заглушку «(empty response)», когда модель промолчала — это не ответ, берём следующую (репетиция 3)
            if ($t -and $t -notmatch '^\(?empty response\)?$') { return [pscustomobject]@{ model = $m; text = $t } }
        } catch { continue }
    }
    return $null
}

# Умеет ли модель вызывать инструменты настоящим tool_use (а не текстом вида <tools>{...}</tools>).
# Без этого исполнитель Claude Code ничего не делает и кончает no_changes за секунды (репетиция 27.11: qwen2.5-coder на Cloudflare).
# Возвращает tool / text / error (репетиция 27.11: одна проба врёт — ошибку сети не путать с ответом текстом)
function Test-ToolCall([string]$Model, [int]$TimeoutSec = 90) {
    $ev = Read-EnvLocal
    $hdr = @{ 'x-api-key' = $ev.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' }
    $tool = @{ name = 'write_file'; description = 'Write text to a file'; input_schema = @{ type = 'object'; properties = @{ path = @{ type = 'string' }; text = @{ type = 'string' } }; required = @('path', 'text') } }
    $b = @{ model = $Model; max_tokens = 600; tools = @($tool); messages = @(@{ role = 'user'; content = 'Call the write_file tool to write the text "ok" into the file a.txt. Do not answer with text.' }) }
    try {
        $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev.OMNIROUTE_URL)/v1/messages" -Headers $hdr `
            -Body ([Text.Encoding]::UTF8.GetBytes(($b | ConvertTo-Json -Depth 8))) -ContentType 'application/json' -TimeoutSec $TimeoutSec
        $r = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
        if (@($r.content | Where-Object { $_.type -eq 'tool_use' }).Count -gt 0) { return 'tool' }
        return 'text'   # ответила, но текстом — исполнитель на ней ничего не сделает
    } catch { return 'error' }   # сеть, лимит, таймаут — о модели ничего не говорит
}

# --- Реестр ролей-субагентов ---------------------------------------------------
function Get-Role([string]$Root, [string]$RoleId) {
    $p = Join-Path $Root 'agents.json'
    if (-not $RoleId -or -not (Test-Path $p)) { return $null }
    return ((Read-Utf8File $p | ConvertFrom-Json).roles | Where-Object { $_.id -eq $RoleId } | Select-Object -First 1)
}

# --- Пожарные: здоровье движков и карантин ------------------------------------
function Get-HealthPath([string]$Root) { return (Join-Path $Root 'runs\_health.json') }

function Get-Health([string]$Root) {
    $p = Get-HealthPath $Root
    if (-not (Test-Path $p)) { return @{} }
    $h = @{}; try { (Read-Utf8File $p | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = $_.Value } } catch {}
    return $h
}

function Test-Quarantined([string]$Root, [string]$Engine) {
    $h = Get-Health $Root
    if (-not $h.ContainsKey($Engine)) { return $false }
    return ([datetime]$h[$Engine].until -gt (Get-Date))
}

function Set-Quarantine([string]$Root, [string]$Engine, [int]$Minutes, [string]$Reason) {
    $h = Get-Health $Root
    $h[$Engine] = [pscustomobject]@{ until = (Get-Date).AddMinutes($Minutes).ToString('s'); reason = $Reason; at = (Get-Date).ToString('s') }
    Write-Utf8File (Get-HealthPath $Root) ([pscustomobject]$h | ConvertTo-Json -Depth 4)
    Add-Content -Path (Join-Path $Root 'runs\_firefighter.log') -Value ("{0}  КАРАНТИН {1} на {2} мин: {3}" -f (Get-Date -Format s), $Engine, $Minutes, $Reason) -Encoding UTF8
}

# Признак исчерпанного лимита (а не разового сбоя): такую модель нет смысла пробовать через 15 минут
$script:LimitPattern = 'cooling down|exhausted|quota|per.?day|daily|RESOURCE_EXHAUSTED|hit your limit|usage.?limit'

# Быстрая параллельная проверка основных моделей движков перед волной (репетиция 4, 27.11: Gemini 3 Flash весь день
# отвечал 429 «cooling down», а волна трижды отдавала ему задачи). Возвращает движки, у которых лимит исчерпан.
# Медленный ответ или таймаут — не повод: в карантин только явный 429 / сообщение о лимите.
# Запасную модель не учитываем: Claude Code переключается на --fallback-model только при 529 (перегрузка), не при 429.
function Find-LimitedEngines([string[]]$Engines, $Cfg, [int]$TimeoutSec = 25) {
    $ev = Read-EnvLocal
    $byModel = @{}
    foreach ($n in $Engines) {
        $e = $Cfg.engines.$n
        if ($e -and $e.type -eq 'claude-omniroute' -and $e.model) { if (-not $byModel[$e.model]) { $byModel[$e.model] = @() }; $byModel[$e.model] += $n }
    }
    if ($byModel.Count -eq 0) { return @() }
    $probe = {
        param($url, $key, $model, $timeout)
        $hdr = @{ 'x-api-key' = $key; Authorization = "Bearer $key"; 'anthropic-version' = '2023-06-01' }
        $b = @{ model = $model; max_tokens = 16; messages = @(@{ role = 'user'; content = 'ok' }) } | ConvertTo-Json -Depth 4
        try {
            Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$url/v1/messages" -Headers $hdr -Body ([Text.Encoding]::UTF8.GetBytes($b)) -ContentType 'application/json' -TimeoutSec $timeout | Out-Null
            return @{ model = $model; code = 200; msg = '' }
        } catch {
            $code = 0; $msg = $_.ErrorDetails.Message
            if ($_.Exception.Response) {
                try { $code = [int]$_.Exception.Response.StatusCode } catch {}
                if (-not $msg) { try { $msg = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() } catch {} }
            }
            if (-not $msg) { $msg = $_.Exception.Message }
            return @{ model = $model; code = $code; msg = "$msg" }
        }
    }
    $pool = [runspacefactory]::CreateRunspacePool(1, [Math]::Min(8, $byModel.Count)); $pool.Open()
    $jobs = foreach ($m in $byModel.Keys) {
        $ps = [powershell]::Create().AddScript($probe).AddArgument($ev.OMNIROUTE_URL).AddArgument($ev.OMNIROUTE_API_KEY).AddArgument($m).AddArgument($TimeoutSec)
        $ps.RunspacePool = $pool
        [pscustomobject]@{ ps = $ps; h = $ps.BeginInvoke() }
    }
    $limited = @()
    foreach ($j in $jobs) {
        $r = $j.ps.EndInvoke($j.h) | Select-Object -First 1; $j.ps.Dispose()
        if ($r -and ($r.code -eq 429 -or ($r.code -ne 200 -and $r.msg -match $script:LimitPattern))) {
            foreach ($n in $byModel[$r.model]) { $limited += [pscustomobject]@{ engine = $n; model = $r.model; reason = (($r.msg -replace '\s+', ' ') + '').Substring(0, [Math]::Min(80, ($r.msg -replace '\s+', ' ').Length)) } }
        }
    }
    $pool.Close(); $pool.Dispose()
    return $limited
}

# Наименее загруженный движок уровня (по числу запусков в runs), без карантина
function Select-EngineForTier([string]$Root, $Cfg, [string]$Tier) {
    $list = @($Cfg.tiers.$Tier | Where-Object { $_ -and -not (Test-Quarantined $Root $_) })
    if ($list.Count -eq 0) {
        # Все бесплатные движки уровня в карантине → резерв Claude (если включён), иначе пробуем как есть
        if ($Cfg.claudeFallback -and $Cfg.claudeFallback.enabled) {
            $fb = if ($Tier -in @('lite', 'translate')) { $Cfg.claudeFallback.lite } else { $Cfg.claudeFallback.default }
            Add-Content -Path (Join-Path $Root 'runs\_firefighter.log') -Value ("{0}  РЕЗЕРВ: все бесплатные '{1}' в карантине → {2}" -f (Get-Date -Format s), $Tier, $fb) -Encoding UTF8
            return $fb
        }
        $list = @($Cfg.tiers.$Tier)
    }
    if ($list.Count -eq 0) { return 'free' }
    $use = @{}; foreach ($e in $list) { $use[$e] = 0 }
    Get-ChildItem (Join-Path $Root 'runs') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $r = Join-Path $_.FullName 'result.json'
        # Идущая сейчас задача весит больше: иначе вся параллельная волна выбирает один и тот же движок
        if (Test-Path $r) { try { $rj = Read-Utf8File $r | ConvertFrom-Json; $en = $rj.engine; if ($use.ContainsKey($en)) { $use[$en] += $(if ($rj.status -eq 'running') { 5 } else { 1 }) } } catch {} }
    }
    # При равенстве — случайный, чтобы задачи, стартовавшие одновременно, разошлись по разным движкам
    return ($list | Sort-Object { $use[$_] }, { Get-Random } | Select-Object -First 1)
}

function Stop-ProcessTree([int]$ProcessId) {
    cmd /c "taskkill /PID $ProcessId /T /F" 2>$null | Out-Null
}

# --- Приёмочные тесты тимлида: tests/acceptance/<Id>.accept.<ext> -------------------
# Имя *.accept.* НЕ попадает в обычный прогон тестов (там *.test.*), поэтому тесты ещё не сделанных задач
# не валят чужие задачи. Запускаются явно: своя задача в run-task, все слитые — в merge-task.
function Get-AcceptanceFiles([string]$Dir, $Cfg, [string[]]$Ids) {
    $ad = if ($Cfg.acceptance -and $Cfg.acceptance.dir) { $Cfg.acceptance.dir } else { 'tests/acceptance' }
    $full = Join-Path $Dir $ad
    if (-not (Test-Path $full)) { return @() }
    return @(Get-ChildItem $full -File -Recurse | Where-Object { $n = $_.Name; $n -match '\.accept\.' -and @($Ids | Where-Object { $n -match "^$([regex]::Escape($_))\." }).Count -gt 0 } |
        ForEach-Object { $_.FullName.Substring($Dir.Length).TrimStart('\', '/') -replace '\\', '/' })
}
function Invoke-Acceptance([string]$Dir, $Cfg, [string[]]$Ids, [string]$Log) {
    $files = @(Get-AcceptanceFiles $Dir $Cfg $Ids)
    if ($files.Count -eq 0) { return $null }
    $tpl = if ($Cfg.acceptance -and $Cfg.acceptance.command) { $Cfg.acceptance.command } else { 'node --test --test-timeout=60000 {files}' }  # репетиция 3: упавший сервер держал тест 5 мин
    $cmd = $tpl.Replace('{files}', (($files | ForEach-Object { "`"$_`"" }) -join ' '))
    return (Invoke-ShellCommand $cmd $Dir $Log 900)
}