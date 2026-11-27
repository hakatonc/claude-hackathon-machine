# Установка dcg (destructive_command_guard) — официальный проверенный способ из
# https://github.com/Dicklesworthstone/destructive_command_guard/blob/main/docs/windows.md
# 1) ставит minisign (winget, jedisct1.minisign), если его нет;
# 2) делает копию ~/.claude/settings.json (dcg добавит туда свой хук);
# 3) скачивает установщик v0.16.0, проверяет подпись minisign и SHA256 — без проверки не запускает;
# 4) ставит dcg.exe в %USERPROFILE%\.local\bin, добавляет в PATH, делает самопроверку, подключает хук Claude Code.
# Права администратора не нужны. Запускать от своего пользователя.
# Откат: dcg uninstall (или вернуть копию settings.json и удалить %USERPROFILE%\.local\bin\dcg.exe).
$ErrorActionPreference = 'Stop'

if (-not (Get-Command minisign -ErrorAction SilentlyContinue)) {
    Write-Host 'Ставлю minisign (проверка подписей)...'
    winget install --id jedisct1.minisign -e --accept-package-agreements --accept-source-agreements --disable-interactivity
    $links = Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
    $env:PATH = [Environment]::GetEnvironmentVariable('PATH', 'User') + ';' + [Environment]::GetEnvironmentVariable('PATH', 'Machine') + ";$links"
    if (-not (Get-Command minisign -ErrorAction SilentlyContinue)) { throw 'minisign не найден после установки — откройте новое окно PowerShell и запустите скрипт снова.' }
}

$settings = Join-Path $env:USERPROFILE '.claude\settings.json'
if (Test-Path $settings) {
    $bak = "$settings.before-dcg-" + (Get-Date -Format 'yyyyMMdd-HHmmss')
    Copy-Item $settings $bak
    Write-Host "Копия настроек Claude: $bak"
}

# ---- официальная функция из docs/windows.md (без изменений) ----
function Install-DcgRelease {
    [CmdletBinding()]
    param([ValidateSet('Normal', 'Easy')][string]$Mode = 'Easy')

    $ErrorActionPreference = 'Stop'
    $tag = 'v0.16.0'
    $expectedHash = 'f662ac7d34d2b7545a0e3ad7d5c7baff561fb6ccf96e75ee31d7f8b37fce7696'
    $key = 'RWSoYi6NXJWzaRs1mJmOwwXrZfPWcq6MXnQlNMLBYKzlIQTLwuVQG6uO'  # gitleaks:allow (публичный ключ minisign из официальной инструкции dcg)
    $verifier = (Get-Command minisign -CommandType Application -ErrorAction Stop).Source

    # Restrict access before writing any downloaded bytes.
    $parent = [Environment]::GetFolderPath('LocalApplicationData')
    if (-not $parent) { throw 'A private local application-data directory is required.' }
    $work = Join-Path $parent ('dcg-install-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $work -ErrorAction Stop
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $acl = New-Object Security.AccessControl.DirectorySecurity
    $acl.SetOwner($sid)
    $acl.SetAccessRuleProtection($true, $false)
    $rule = New-Object Security.AccessControl.FileSystemAccessRule -ArgumentList @(
        $sid, 'FullControl', 'ContainerInherit, ObjectInherit', 'None', 'Allow'
    )
    $acl.AddAccessRule($rule)
    Set-Acl -LiteralPath $work -AclObject $acl -ErrorAction Stop
    Write-Host "Installer verification files: $work"

    # Windows PowerShell 5.1 may otherwise default to TLS 1.0/1.1.
    [Net.ServicePointManager]::SecurityProtocol = `
        [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $base = "https://github.com/Dicklesworthstone/destructive_command_guard/releases/download/$tag"
    $installer = Join-Path $work 'install.ps1'
    $signature = Join-Path $work 'install.ps1.minisig'
    foreach ($asset in @('install.ps1', 'install.ps1.minisig')) {
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 120 `
            -UserAgent 'destructive_command_guard-installer' `
            -Uri "$base/$asset" -OutFile (Join-Path $work $asset) -ErrorAction Stop
    }

    # PowerShell 5.1 can wrap successful native stderr as NativeCommandError.
    # Decide verification from the actual process exit code, including failure
    # to start the verifier, rather than from stderr or a stale LASTEXITCODE.
    # Native processes update the global automatic variable. An unqualified
    # assignment here would shadow it in this function (PowerShell 5.1 and 7).
    $global:LASTEXITCODE = -1
    $ErrorActionPreference = 'Continue'
    try {
        & $verifier -Vm $installer -x $signature -P $key
        $signatureExit = $global:LASTEXITCODE
    } finally {
        $ErrorActionPreference = 'Stop'
    }
    if ($signatureExit -ne 0) { throw 'Installer signature verification failed.' }
    $actualHash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256 -ErrorAction Stop).Hash
    if ($actualHash.ToLowerInvariant() -cne $expectedHash) {
        throw 'Installer does not match the pinned release; refusing execution.'
    }

    # Allow this authenticated file under RemoteSigned without changing policy.
    Unblock-File -LiteralPath $installer -ErrorAction Stop
    # A PS1 invoked in-process can leave an incidental native exit code behind
    # (including the self-test's expected denial). A child -File invocation
    # reports the script's completion, explicit exit, or terminating exception.
    $powerShell = (Get-Process -Id $PID -ErrorAction Stop).Path
    $installArgs = @('-NoProfile', '-File', ('"' + $installer + '"'),
        '-Version', $tag, '-RequireMinisign', '-Verify')
    if ($Mode -eq 'Easy') { $installArgs += '-EasyMode' }
    $installProcess = Start-Process -FilePath $powerShell -ArgumentList $installArgs `
        -Wait -PassThru -NoNewWindow -ErrorAction Stop
    if ($null -eq $installProcess.ExitCode -or $installProcess.ExitCode -ne 0) {
        throw "Installer failed with exit code $($installProcess.ExitCode)."
    }
}

# ---- конец официальной функции ----

Install-DcgRelease -Mode Easy
Write-Host ""
Write-Host "Готово. Откройте новое окно PowerShell и проверьте: dcg --version"
