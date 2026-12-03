<#
.SYNOPSIS
  新建一期 Vibe 知识大赏（Windows 包装）
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File new-film.ps1 -Id 01 -Template A -Title "本福特定律"
#>
param(
    [Parameter(Mandatory = $true)][string]$Id,
    [Parameter(Mandatory = $true)][ValidateSet("A","B","C","D","E","F")][string]$Template,
    [Parameter(Mandatory = $true)][string]$Title,
    [string]$Workspace = $env:VK_WS,
    [string]$Series = "vk",
    [string]$VoiceRef = ""
)

$ErrorActionPreference = "Stop"
$py = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
$tool = Join-Path $PSScriptRoot "..\tools\new_film.py"

$argv = @($tool, $Id, "--template", $Template, "--title", $Title, "--series", $Series)
if ($Workspace) { $argv += @("--ws", $Workspace) }
if ($VoiceRef) { $argv += @("--voice-ref", $VoiceRef) }

& $py @argv
exit $LASTEXITCODE
