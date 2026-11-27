# Создать проект хакатона из шаблона: powershell -File new-project.ps1 -Name my-hack -Path C:\hack
param(
    [Parameter(Mandatory)] [string]$Name,
    [string]$Path = (Get-Location).Path,
    [switch]$GitHub   # создать приватный репозиторий на GitHub и отправить каркас (нужен gh auth login)
)
. "$PSScriptRoot\common.ps1"
$dst = Join-Path $Path $Name
if (Test-Path $dst) { throw "Папка $dst уже существует." }
New-Item -ItemType Directory -Force $dst | Out-Null
Copy-Item -Recurse -Force (Join-Path $script:KitPath 'template\*') $dst
Move-Item (Join-Path $dst 'gitignore.txt') (Join-Path $dst '.gitignore') -Force
# MCP-инструменты проекта (Playwright — проверка в браузере, Context7 — свежая документация); только для этого проекта
Move-Item (Join-Path $dst 'mcp.json.txt') (Join-Path $dst '.mcp.json') -Force
New-Item -ItemType Directory -Force (Join-Path $dst 'docs') | Out-Null

$cfgPath = Join-Path $dst 'machine.config.json'
$kitJson = ($script:KitPath -replace '\\', '\\')
Write-Utf8File $cfgPath ((Read-Utf8File $cfgPath).Replace('__KIT_PATH__', $kitJson))

Push-Location $dst
try {
    Invoke-Git init -q -b main
    Invoke-Git add -A
    Invoke-Git commit -q -m "Каркас проекта из Claude Hackathon Kit"
    # Хук pre-push: Gitleaks проверяет историю на ключи — утёкший ключ не уйдёт на GitHub
    $hook = Join-Path $dst '.git\hooks\pre-push'
    $hookText = @'
#!/bin/sh
# Claude Hackathon Kit: проверка ключей перед push (Gitleaks)
GL=$(command -v gitleaks)
[ -z "$GL" ] && [ -n "$LOCALAPPDATA" ] && GL="$(cygpath -u "$LOCALAPPDATA")/Microsoft/WinGet/Links/gitleaks.exe"
if [ -n "$GL" ] && [ -e "$GL" ]; then
  "$GL" git . --no-banner --redact --log-level error || { echo "Gitleaks нашёл ключи — push отменён (подробно: gitleaks git . -v)"; exit 1; }
else
  echo "gitleaks не найден — push без проверки ключей"
fi
'@
    [System.IO.File]::WriteAllText($hook, ($hookText -replace "`r`n", "`n"), $script:Utf8NoBom)
    Write-Output "Защита ключей: хук pre-push с Gitleaks установлен"
    if ($GitHub) {
        $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
        if (-not $gh) { Write-Output "GitHub: gh не установлен — пропускаю (winget install GitHub.cli)" }
        else {
            $ErrorActionPreference = 'Continue'   # gh пишет в stderr — в PS 5.1 при Stop это обрывает скрипт
            & $gh auth status 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Output "GitHub: сначала войди — gh auth login. Потом: gh repo create $Name --private --source . --push" }
            else { & $gh repo create $Name --private --source . --push 2>&1 | ForEach-Object { "GitHub: $_" } }
        }
    }
} finally { Pop-Location }
# Карта проекта (Graphify): только код, без ИИ и без трат лимитов Claude; обновляется на каждом коммите
# graphify ставится через pip --user: его папка может ещё не попасть в PATH текущего окна
Get-ChildItem "$env:APPDATA\Python" -Directory -Filter 'Python*' -ErrorAction SilentlyContinue | ForEach-Object { $s = Join-Path $_.FullName 'Scripts'; if ((Test-Path "$s\graphify.exe") -and $env:Path -notlike "*$s*") { $env:Path += ";$s" } }
if (Get-Command graphify -ErrorAction SilentlyContinue) {
    $env:GRAPHIFY_BACKEND = 'none'; $env:GRAPHIFY_QUERY_LOG_DISABLE = '1'
    Push-Location $dst
    try {
        & graphify install --project 2>&1 | Out-Null
        & graphify hook install 2>&1 | Out-Null
        Write-Output "Карта проекта: graphify подключён (строится командой: graphify extract . --code-only)"
    } finally { Pop-Location }
} else { Write-Output "Карта проекта: graphify не установлен (pip install --user graphifyy) — пропускаю" }
# graphify install правит CLAUDE.md/settings.json уже ПОСЛЕ первого коммита → дерево «грязное», run-batch/merge-task
# отказываются работать (найдено на репетиции 3). Убираем его запасной файл и докоммичиваем.
Remove-Item (Join-Path $dst '.claude\settings.json.graphify-bak') -Force -ErrorAction SilentlyContinue
Push-Location $dst
try {
    if (Invoke-Git status --porcelain) { Invoke-Git add -A; Invoke-Git commit -q -m "graphify: подключение карты проекта" }
} finally { Pop-Location }
Write-Output "Готово: $dst"
Write-Output "Дальше: cd `"$dst`"; claude   →  /hack-mvp"
