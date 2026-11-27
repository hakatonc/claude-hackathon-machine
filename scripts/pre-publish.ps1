# Проверка перед публикацией: ключи в истории git (Gitleaks), .env в git, незаполненный README.
#   powershell -File pre-publish.ps1 [-Root <папка проекта>]
# Выход 0 — можно публиковать, 1 — есть проблемы.
param([string]$Root = (Get-Location).Path)
. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'   # после common.ps1 (там Stop): gitleaks пишет в stderr
$problems = @()
Push-Location $Root
try {
    # 1. Gitleaks по всей истории
    if (Get-Command gitleaks -ErrorAction SilentlyContinue) {
        $rep = Join-Path $env:TEMP "gitleaks-$PID.json"
        & gitleaks git . --no-banner --redact --log-level error --report-format json --report-path $rep 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) {
            $found = @(); try { $found = Get-Content $rep -Raw -Encoding UTF8 | ConvertFrom-Json } catch {}
            foreach ($f in $found) { $problems += "КЛЮЧ: $($f.RuleID) в $($f.File):$($f.StartLine) (коммит $($f.Commit.Substring(0,7)))" }
            if (-not $found) { $problems += "Gitleaks нашёл утечки (подробнее: gitleaks git . -v)" }
        }
        Remove-Item $rep -ErrorAction SilentlyContinue
    } else { $problems += "gitleaks не установлен (winget install Gitleaks.Gitleaks)" }

    # 2. .env-файлы в git
    $tracked = Invoke-Git ls-files
    foreach ($t in $tracked) { if ($t -match '(^|/)\.env(\..+)?$' -and $t -notmatch '\.example$') { $problems += "В git лежит файл с ключами: $t" } }

    # 3. README заполнен
    if (-not (Test-Path 'README.md')) { $problems += 'Нет README.md' }
    else {
        $r = Get-Content 'README.md' -Raw -Encoding UTF8
        $left = ([regex]::Matches($r, '⟨[^⟩]*⟩')).Count
        if ($left) { $problems += "README: не заполнено полей ⟨…⟩: $left" }
    }
} finally { Pop-Location }

if ($problems) { Write-Output "НЕЛЬЗЯ публиковать:"; $problems | ForEach-Object { Write-Output " - $_" }; exit 1 }
Write-Output "Проверка пройдена: ключей в истории нет, .env не в git, README заполнен."
exit 0
