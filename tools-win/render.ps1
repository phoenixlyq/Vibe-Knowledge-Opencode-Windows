<#
.SYNOPSIS
  渲染当前系列的 cine 队列（Windows）。
.DESCRIPTION
  默认走分段增量渲染（segment.py）：改一段只重渲一段，不再整片重跑。
  参数透传到 queue.ps1：
    -Full             整片录制（旧行为，仅排查用）
    -Only B05,B07     明确改了哪几拍，直接重渲覆盖的段（最快）
    -Frames 96:144    只看某段效果（不覆盖正式 picture.mp4）
    -Force            无视缓存全部重渲（换引擎/大改后）
    -NoProbe          跳过抽帧校验（快，但可能漏掉改动）
    -Jobs 2           并行渲多段（核显/软件渲染下会互相抢 GPU，保持 1）
    -Gpu d3d11        强制 GPU；auto=Windows 先试 d3d11，失败自动切软件渲染
#>
param(
    [string]$Series = "vk",
    [int]$Port = 8964,
    [switch]$Full,
    [int]$Jobs = 1,
    [double]$Probe = 1.0,
    [string]$Only = "",
    [string]$Frames = "",
    [switch]$Force,
    [switch]$NoProbe,
    [string]$Gpu = "auto"
)

$ErrorActionPreference = "Stop"
$ws = if ($env:VK_WS) { $env:VK_WS } else { throw "未设置 VK_WS" }
$queue = Join-Path $ws "examples\$Series\cine\tools\queue.ps1"
if (-not (Test-Path $queue)) { throw "找不到 queue.ps1：$queue（先跑一次 new-film.ps1 建系列）" }

$a = @{ Port = $Port; Jobs = $Jobs; Probe = $Probe; Gpu = $Gpu }
if ($Full) { $a.Full = $true }
if ($Only) { $a.Only = $Only }
if ($Frames) { $a.Frames = $Frames }
if ($Force) { $a.Force = $true }
if ($NoProbe) { $a.NoProbe = $true }

& $queue @a
exit $LASTEXITCODE
