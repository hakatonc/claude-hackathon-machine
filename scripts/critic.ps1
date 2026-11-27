<#
  Жёсткий критик БЕЗ контекста: видит только переданный документ (план, MVP, архитектуру, ТЗ) и ищет дыры.
  Бесплатно (Nemotron Ultra → Cohere Reasoning → GPT-OSS 120B). Идея: ревьюер без «замыленного глаза».
  Пример: powershell -File critic.ps1 -File docs\MVP.md   |   -Text "план..."
#>
param([string]$File, [string]$Text, [string[]]$Models = @('openrouter/nvidia/nemotron-3-ultra-550b-a55b:free', 'cohere/command-a-reasoning-08-2025', 'groq/openai/gpt-oss-120b', 'zai/glm-4.7-flash'))
. "$PSScriptRoot\common.ps1"
$ErrorActionPreference = 'Continue'
if ($File) { $Text = Read-Utf8File (Resolve-Path $File).Path }
if (-not $Text) { throw 'Передай -File или -Text' }
$system = @'
You are a ruthless, context-free critic for a 24-hour hackathon team. You see ONLY the document below.
Find what will break or waste time. Be specific and harsh, no praise, no filler. Answer in Russian.
Format:
ОЦЕНКА: N/10
КРИТИЧНО (сломает демо/сроки): up to 5 bullets
РИСКИ: up to 5 bullets
ЛИШНЕЕ (выкинуть ради срока): up to 3 bullets
ЧЕГО НЕ ХВАТАЕТ: up to 3 bullets
'@
$r = Invoke-FreeModel -Models $Models -Prompt $Text -System $system -MaxTokens 1500 -TimeoutSec 180
if (-not $r) { Write-Output 'Критик недоступен: все модели не ответили.'; exit 1 }
Write-Output "[критик: $($r.model)]"
Write-Output $r.text
