<#
.SYNOPSIS
  Windows 成片质检包装
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File qa.ps1 -Video "D:\Vibe知识大赏\workspace\output\01_xxx.mp4"
#>
param(
    [Parameter(Mandatory = $true)][string]$Video,
    [double]$Every = 3,
    [string]$Out = ""
)

$ErrorActionPreference = "Stop"
$py = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
$tool = Join-Path $PSScriptRoot "..\tools\qa.py"

if (-not (Test-Path $Video)) { throw "找不到成片：$Video" }
$argv = @($tool, $Video, "--every", "$Every")
if ($Out) { $argv += @("--out", $Out) }

& $py @argv
exit $LASTEXITCODE
