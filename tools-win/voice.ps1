<#
.SYNOPSIS
  Windows 配音包装：MiMo TTS + 逐字对齐（可选 whisper）+ ASR 回读
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File voice.ps1 -Lesson 01
  powershell -ExecutionPolicy Bypass -File voice.ps1 -Lesson 01 -Qa
#>
param(
    [Parameter(Mandatory = $true)][string]$Lesson,
    [string]$Series = "vk",
    [string]$Gap = "0.2",
    [string]$Lead = "0.3",
    [int]$Jobs = 2,
    [switch]$Qa
)

$ErrorActionPreference = "Stop"
$py = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
$ws = if ($env:VK_WS) { $env:VK_WS } else { Join-Path $HOME "Desktop\vibe-knowledge" }
$S = Join-Path $ws "examples\$Series"
$L = Join-Path $S "lessons\$Lesson"
$tts = Join-Path $PSScriptRoot "..\..\ai-teardown\engine\scripts\tts_mimo.py"

if (-not (Test-Path (Join-Path $L "narration.json"))) {
    throw "找不到 narration.json：$L"
}
if (-not (Test-Path $tts)) {
    throw "找不到 tts_mimo.py：$tts（确认 ai-teardown 已安装到 ~/.claude/skills）"
}

$argv = @($tts, (Join-Path $L "narration.json"), (Join-Path $L "build"), "--gap", $Gap, "--lead", $Lead, "--jobs", "$Jobs")
if ($Qa) { $argv += "--qa" }

& $py @argv
exit $LASTEXITCODE
