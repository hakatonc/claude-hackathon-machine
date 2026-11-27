# Проверка моделей через OmniRoute в формате Claude (как их видят исполнители).
# Пример: powershell -File test-models.ps1 -Models oc/big-pickle,gemini/gemini-3-flash-preview
#         powershell -File test-models.ps1 -Prefix oc/        (все модели провайдера)
param([string[]]$Models, [string]$Prefix, [int]$TimeoutSec = 60)
. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'
$ev = Read-EnvLocal
$h = @{ 'x-api-key' = $ev.OMNIROUTE_API_KEY; Authorization = "Bearer $($ev.OMNIROUTE_API_KEY)"; 'anthropic-version' = '2023-06-01' }
$Models = @($Models | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
if ($Prefix) {
    $all = (Invoke-RestMethod -Uri "$($ev.OMNIROUTE_URL)/v1/models" -Headers $h -TimeoutSec 20).data.id
    $Models += @($all | Where-Object { $_.StartsWith($Prefix) })
}
$prompt = 'Write a JavaScript function add(a,b) that returns a+b. Reply with code only.'
foreach ($m in $Models) {
    $body = @{ model = $m; max_tokens = 200; messages = @(@{ role = 'user'; content = $prompt }) } | ConvertTo-Json -Depth 4
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $raw = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($ev.OMNIROUTE_URL)/v1/messages" -Headers $h `
            -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec $TimeoutSec
        $r = [Text.Encoding]::UTF8.GetString($raw.RawContentStream.ToArray()) | ConvertFrom-Json
        $txt = (($r.content | Where-Object { $_.type -eq 'text' }).text -join ' ') -replace '\s+', ' '
        $ok = $txt -match 'return'
        "{0,-4} {1,-50} {2,5:N1}s  {3}" -f $(if ($ok) { 'OK' } else { '??' }), $m, $sw.Elapsed.TotalSeconds, $txt.Substring(0, [Math]::Min(60, $txt.Length))
    } catch {
        $msg = $_.ErrorDetails.Message
        if (-not $msg -and $_.Exception.Response) {
            try { $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream(), [Text.Encoding]::UTF8); $msg = $sr.ReadToEnd() } catch {}
        }
        if (-not $msg) { $msg = $_.Exception.Message }
        $mm = [regex]::Match($msg, '"message"\s*:\s*"([^"]+)"'); if ($mm.Success) { $msg = $mm.Groups[1].Value }
        "{0,-4} {1,-50} {2,5:N1}s  {3}" -f 'FAIL', $m, $sw.Elapsed.TotalSeconds, ($msg -replace '\s+', ' ').Substring(0, [Math]::Min(90, ($msg -replace '\s+', ' ').Length))
    }
}
