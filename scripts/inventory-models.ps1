# Полная инвентаризация: проверяет каждую чат-модель подключённых провайдеров и пишет docs/models-inventory.csv
# Пример: powershell -File inventory-models.ps1 [-Prefixes gemini/,groq/] [-SkipPrefixes openrouter/]
param([string[]]$Prefixes = @('gemini/', 'groq/', 'zai/', 'cf/', 'cohere/', 'openrouter/'), [int]$TimeoutSec = 45, [switch]$IncludeOpenRouter)
. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'
$ev = Read-EnvLocal
$h = @{ 'x-api-key' = $ev.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' }
$all = (Invoke-RestMethod -Uri "$($ev.OMNIROUTE_URL)/v1/models" -Headers $h -TimeoutSec 20).data.id
$skip = 'embed|rerank|whisper|tts|speech|transcri|image|vision-only|guard|safeguard|moderation|-vl-?only|aqa|imagen|veo|lyria|audio'
$out = Join-Path (Split-Path $PSScriptRoot -Parent) 'docs\models-inventory.csv'
$rows = @()
$prompt = 'Write a JavaScript function isPrime(n) that returns true if n is prime. Reply with code only.'
foreach ($p in $Prefixes) {
    if ($p -eq 'openrouter/' -and -not $IncludeOpenRouter) { $models = @($all | Where-Object { $_.StartsWith($p) -and $_ -match ':free$' }) }
    else { $models = @($all | Where-Object { $_.StartsWith($p) }) }
    $models = @($models | Where-Object { $_ -notmatch $skip } | Sort-Object -Unique)
    if ($p -eq 'openrouter/' -and -not $IncludeOpenRouter) { Write-Output "$p — $($models.Count) моделей, не проверяю (бережём 50 запросов/день), только список"; foreach ($m in $models) { $rows += [pscustomobject]@{ model = $m; status = 'not-tested'; sec = ''; note = 'OpenRouter free' } }; continue }
    Write-Output "=== $p ($($models.Count))"
    & omniroute resilience reset --provider ($p.TrimEnd('/') -replace '^cf$', 'cloudflare-ai') --all-cooldowns --yes 2>$null | Out-Null
    foreach ($m in $models) {
        $body = @{ model = $m; max_tokens = 300; messages = @(@{ role = 'user'; content = $prompt }) } | ConvertTo-Json -Depth 4
        $sw = [Diagnostics.Stopwatch]::StartNew(); $status = 'FAIL'; $note = ''
        try {
            $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev.OMNIROUTE_URL)/v1/messages" -Headers $h `
                -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec $TimeoutSec
            $r = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
            $txt = (($r.content | Where-Object { $_.type -eq 'text' }).text -join ' ')
            if ($txt -match 'function|=>|return') { $status = 'OK' } else { $status = 'EMPTY'; $note = ($txt -replace '\s+', ' ').Substring(0, [Math]::Min(60, $txt.Length)) }
        } catch {
            $msg = $_.ErrorDetails.Message
            if (-not $msg -and $_.Exception.Response) { try { $msg = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream(), [Text.Encoding]::UTF8)).ReadToEnd() } catch {} }
            if (-not $msg) { $msg = $_.Exception.Message }
            $mm = [regex]::Match($msg, '"message"\s*:\s*"([^"]+)"'); if ($mm.Success) { $msg = $mm.Groups[1].Value }
            $note = ($msg -replace '\s+', ' ').Substring(0, [Math]::Min(100, ($msg -replace '\s+', ' ').Length))
            if ($note -match 'exhausted|cooldown|locked|banned') { & omniroute resilience reset --provider ($p.TrimEnd('/') -replace '^cf$', 'cloudflare-ai') --all-cooldowns --yes 2>$null | Out-Null }
        }
        $sec = [Math]::Round($sw.Elapsed.TotalSeconds, 1)
        $rows += [pscustomobject]@{ model = $m; status = $status; sec = $sec; note = $note }
        Write-Output ("{0,-5} {1,-55} {2,5}s {3}" -f $status, $m, $sec, $note)
        Start-Sleep -Milliseconds 800
    }
}
$rows | Export-Csv -Path $out -NoTypeInformation -Encoding UTF8
Write-Output "Готово: $out — OK: $(@($rows | Where-Object status -eq 'OK').Count) из $($rows.Count)"
