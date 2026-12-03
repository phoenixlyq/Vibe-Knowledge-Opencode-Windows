<#
.SYNOPSIS
  触发当前工作区的 cine 渲染队列（Windows）
#>
param(
    [string]$Series = "vk",
    [int]$Port = 8964
)

$ErrorActionPreference = "Stop"
$ws = if ($env:VK_WS) { $env:VK_WS } else { throw "未设置 VK_WS" }
$queue = Join-Path $ws "examples\$Series\cine\tools\queue.ps1"
if (-not (Test-Path $queue)) { throw "找不到 queue.ps1：$queue（先跑一次 new-film.ps1 建工作区）" }
& $queue -Port $Port
exit $LASTEXITCODE
