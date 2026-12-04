<#
.SYNOPSIS
  升级已存在的工作区系列：同步新版 cine 渲染工具（含分段增量 segment.py）。
.DESCRIPTION
  只同步 cine/engine 与 cine/tools，保留 lessons/、assets/、queue.txt；覆盖前备份到 cine/_backup_<时间>/。
.EXAMPLE
  powershell -File .\tools-win\upgrade-series.ps1
  powershell -File .\tools-win\upgrade-series.ps1 -Series vk -Workspace D:\Vibe知识大赏\workspace
#>
param(
    [string]$Series = "vk",
    [string]$Workspace = $env:VK_WS
)

$ErrorActionPreference = "Stop"
if (-not $Workspace) { throw "未设置 VK_WS，或传 -Workspace" }
$py = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
$tool = Join-Path $PSScriptRoot "..\tools\upgrade_series.py"
$sd = Join-Path $Workspace "examples\$Series"

& $py $tool $sd
exit $LASTEXITCODE
