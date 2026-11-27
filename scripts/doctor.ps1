# Диагностика: всё ли готово к работе машины. -Ping — проверить ответ модели через OmniRoute.
param([switch]$Ping, [string]$Model = 'gemini/gemini-3-flash-preview', [switch]$Quarantine, [string]$Root)
. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'
function Show-Check($ok, $name, $hint) {
    if ($ok) { Write-Output "  [OK]  $name" } else { Write-Output "  [!!]  $name  →  $hint" }
}
Write-Output "Claude Hackathon Kit — проверка"
foreach ($c in @('git', 'claude', 'node', 'omniroute')) {
    Show-Check ([bool](Get-Command $c -ErrorAction SilentlyContinue)) $c "не установлен (ставишь сам)"
}
Show-Check ([bool](Get-Command codex -ErrorAction SilentlyContinue)) 'codex (необязательно)' 'не установлен — engine codex недоступен'

$ev = Read-EnvLocal
Show-Check (Test-Path (Join-Path $script:KitPath '.env.local')) '.env.local' 'скопируй .env.example → .env.local'
Show-Check ([bool]$ev.OMNIROUTE_API_KEY) 'OMNIROUTE_API_KEY' 'создай ключ в панели OmniRoute (omniroute dashboard → API Keys)'

$up = $false
try { $r = Invoke-WebRequest -UseBasicParsing -Uri "$($ev.OMNIROUTE_URL)/v1/models" -TimeoutSec 20 -Headers @{ Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)" }; $up = $true }
catch { if ($_.Exception.Response) { $up = $true } }
Show-Check $up "OmniRoute отвечает ($($ev.OMNIROUTE_URL))" 'запусти: omniroute serve'

if ($up -and $ev.OMNIROUTE_API_KEY) {
    try {
        $models = (Invoke-RestMethod -Uri "$($ev.OMNIROUTE_URL)/v1/models" -Headers @{ Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)" } -TimeoutSec 10).data.id
        Write-Output "  Моделей доступно: $(@($models).Count). Примеры: $((@($models) | Select-Object -First 8) -join ', ')"
    } catch { Show-Check $false 'список моделей' "ключ не подходит: $($_.Exception.Message)" }
}

if ($Ping) {
    $body = @{ model = $Model; max_tokens = 400; messages = @(@{ role = 'user'; content = 'Ответь одним словом: работает' }) } | ConvertTo-Json -Depth 4
    try {
        $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev.OMNIROUTE_URL)/v1/messages" -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' `
            -Headers @{ 'x-api-key' = $ev.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' } -TimeoutSec 60
        $resp = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
        Show-Check $true "Anthropic-формат через OmniRoute ($Model): $(($resp.content | Select-Object -First 1).text)" ''
    } catch { Show-Check $false "Anthropic-формат через OmniRoute ($Model)" $_.Exception.Message }
}

# Утренняя проверка: каждый движок проекта (основная модель) — отвечает ли; молчащие → карантин, волны их не возьмут
if ($Quarantine) {
    $proj = Get-ProjectRoot $Root
    $pcfg = Get-MachineConfig $proj
    $qMin = if ($pcfg.firefighter -and $pcfg.firefighter.quarantineMin) { [int]$pcfg.firefighter.quarantineMin } else { 15 }
    Write-Output "Проверка движков проекта ($proj):"
    foreach ($p in $pcfg.engines.PSObject.Properties) {
        $e = $p.Value
        if ($e.type -ne 'claude-omniroute' -or -not $e.model) { continue }
        $r = Invoke-FreeModel -Models @($e.model) -Prompt 'Ответь одним словом: работает' -MaxTokens 600 -TimeoutSec 90
        if (-not ($r -and $r.text)) { Start-Sleep -Seconds 20; $r = Invoke-FreeModel -Models @($e.model) -Prompt 'Ответь одним словом: работает' -MaxTokens 600 -TimeoutSec 90 }  # второй шанс: разовые сбои не в карантин
        # одна проба врёт (репетиция 27.11): в карантин — только если модель ДВАЖДЫ ответила текстом; ошибка сети/лимита — не повод
        $tc = if ($r -and $r.text) { Test-ToolCall $e.model } else { '' }
        if ($tc -ne 'tool' -and $tc) { Start-Sleep -Seconds 5; $tc2 = Test-ToolCall $e.model; if ($tc2 -eq 'tool' -or $tc -eq 'error' -or $tc2 -eq 'error') { $tc = 'tool' } }
        if ($r -and $r.text -and $tc -eq 'text') {
            # отвечает текстом, но инструменты не вызывает → исполнитель ничего не сделает (репетиция 27.11)
            Set-Quarantine $proj $p.Name $qMin 'утренняя проверка: не вызывает инструменты'
            Show-Check $false "$($p.Name) ($($e.model))" "отвечает, но не вызывает инструменты → карантин на $qMin мин; замените модель в machine.config.json"
        }
        elseif ($r -and $r.text) { Show-Check $true "$($p.Name) ($($e.model))" '' }
        elseif ($e.fallbackModel -and ($rf = Invoke-FreeModel -Models @($e.fallbackModel) -Prompt 'Ответь одним словом: работает' -MaxTokens 600 -TimeoutSec 90) -and $rf.text) {
            # основная молчит, запасная отвечает. Claude Code переключается на --fallback-model только при 529 (перегрузка),
            # а при 429 (лимит) — нет (репетиция 4, 27.11): такой движок в карантин и подсказка поменять модели местами
            if (@(Find-LimitedEngines @($p.Name) $pcfg).Count -gt 0) {
                $lMin = if ($pcfg.firefighter -and $pcfg.firefighter.limitQuarantineMin) { [int]$pcfg.firefighter.limitQuarantineMin } else { 120 }
                Set-Quarantine $proj $p.Name $lMin "утренняя проверка: лимит $($e.model) исчерпан"
                Show-Check $false "$($p.Name) ($($e.model))" "лимит исчерпан → карантин на $lMin мин; запасная $($e.fallbackModel) отвечает — поменяйте model и fallbackModel местами"
            }
            else { Write-Output "  [~]   $($p.Name) ($($e.model))  →  основная не отвечает, работает запасная $($e.fallbackModel)" }
        }
        else { Set-Quarantine $proj $p.Name $qMin 'утренняя проверка: модель не отвечает'; Show-Check $false "$($p.Name) ($($e.model))" "не отвечает → карантин на $qMin мин" }
    }
}

# После обновления OmniRoute через npm строка INITIAL_PASSWORD возвращается и сбрасывает пароль панели (история-сессии, ошибка 1)
$orEnv = Join-Path $env:APPDATA 'npm\node_modules\omniroute\.env'
if ((Test-Path $orEnv) -and (Select-String -Path $orEnv -Pattern '^\s*INITIAL_PASSWORD\s*=' -Quiet)) {
    Show-Check $false 'OmniRoute: в .env снова есть INITIAL_PASSWORD (после обновления)' "закомментируйте строку в $orEnv, иначе пароль панели будет сбрасываться"
}

# Ключ шифрования OmniRoute должен лежать в файле: иначе при перезапуске (вход в Windows) ключи провайдеров
# становятся нечитаемыми и все модели отвечают 401 «authentication expired» (репетиция 2, 27.11)
$orData = Join-Path $HOME '.omniroute'
if (Test-Path (Join-Path $orData 'storage.sqlite')) {
    $keyLine = @(@((Join-Path $orData '.env'), $orEnv) | Where-Object { Test-Path $_ } | ForEach-Object { Select-String -Path $_ -Pattern '^\s*STORAGE_ENCRYPTION_KEY\s*=\s*\S' })
    Show-Check ($keyLine.Count -gt 0) 'OmniRoute: ключ шифрования сохранён в файле' "впиши STORAGE_ENCRYPTION_KEY (openssl rand -hex 32) в $orData\.env — иначе после перезапуска ключи провайдеров пропадут"
    $appLog = Join-Path $orData 'logs\application\app.log'
    if (Test-Path $appLog) {
        $since = (Get-Date).ToUniversalTime().AddHours(-2).ToString('s')
        $bad = @(Get-Content $appLog -Tail 400 | Where-Object { $_ -match 'Cannot decrypt|Decryption failed|authentication expired' -and $_ -match '"(timestamp|time)":"([^"]+)"' -and $Matches[2] -gt $since })
        Show-Check ($bad.Count -eq 0) 'OmniRoute: ключи провайдеров читаются' "за 2 часа $($bad.Count) ошибок расшифровки — вставь ключи провайдеров заново в панели http://127.0.0.1:20128"
    }
}

$free = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
Show-Check ($free -ge 1.5) "Свободно ОЗУ: $free ГБ" 'мало памяти: закрой браузер/IDE или уменьши maxParallel'
