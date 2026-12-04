<#
.SYNOPSIS
  Windows 版 cine 渲染队列（替代 queue.sh）
.DESCRIPTION
  逐行处理 cine/queue.txt（课号|标题|封面秒），依次执行：
    clips.py -> segment.py（分段增量渲染，默认）/ record.py（-Full 整片）-> finish.py -> 复制成片到 $env:VK_WS\output
  用法：
    powershell -ExecutionPolicy Bypass -File queue.ps1
    powershell -ExecutionPolicy Bypass -File queue.ps1 -Only B05,B07      # 明确改了哪几拍，最快
    powershell -ExecutionPolicy Bypass -File queue.ps1 -Frames 96:144    # 只看某段效果（不覆盖正式 picture）
    powershell -ExecutionPolicy Bypass -File queue.ps1 -Force            # 无视缓存全部重渲
    powershell -ExecutionPolicy Bypass -File queue.ps1 -Full             # 回到整片录制
#>
param(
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

# series root = <series>/cine/tools/../..
$S = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$PY = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
$QueueFile = Join-Path $S "cine\queue.txt"
$OutRoot = if ($env:VK_WS) { Join-Path $env:VK_WS "output" } else { Join-Path $S "output" }
New-Item -ItemType Directory -Force $OutRoot | Out-Null

if (-not (Test-Path $QueueFile)) {
    Write-Host "没有队列文件：$QueueFile"
    exit 0
}

# 检查 Python 依赖
& $PY -c "import numpy, scipy, PIL, playwright" 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Error "$PY 缺少 numpy/scipy/pillow/playwright。请设置 `$env:CINE_PY 指向装好依赖的 Python。"
    exit 1
}

# 起本地静态服务器（如果端口没人在听）
$server = $null
# TIME_WAIT 的端口 TCP 探测会误判，所以直接用 HTTP 探测
$probePort = $false
try {
    $probePort = (Invoke-WebRequest -Uri "http://127.0.0.1:$Port/cine/index.html" -UseBasicParsing -TimeoutSec 2).StatusCode -eq 200
} catch {
    $probePort = $false
}
if (-not $probePort) {
    $server = Start-Process -FilePath $PY `
        -ArgumentList @("-m", "http.server", "$Port", "--bind", "127.0.0.1") `
        -WorkingDirectory $S -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 1
    Write-Host "静态服务器：http://127.0.0.1:$Port （PID $($server.Id)）"
}

function Read-QueueLines([string]$path) {
    # queue.txt 可能是 UTF-8（带/不带 BOM）也可能是系统 ANSI（中文 Windows = GBK）；严格试 UTF-8，失败回退 ANSI
    $bytes = [IO.File]::ReadAllBytes($path)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        return ([Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3) -split "`r?`n")
    }
    try {
        $strict = New-Object Text.UTF8Encoding($false, $true)
        return ($strict.GetString($bytes) -split "`r?`n")
    } catch {
        return ([Text.Encoding]::Default.GetString($bytes) -split "`r?`n")
    }
}

function Convert-SafeName([string]$name) {
    $bad = [IO.Path]::GetInvalidFileNameChars()
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $name.ToCharArray()) {
        if ($bad -contains $ch) { [void]$sb.Append("_") } else { [void]$sb.Append($ch) }
    }
    $s = $sb.ToString().Trim()
    if ([string]::IsNullOrWhiteSpace($s)) { $s = "untitled" }
    return $s
}

$probeStr = $Probe.ToString([Globalization.CultureInfo]::InvariantCulture)

try {
    Push-Location $S
    foreach ($line in (Read-QueueLines $QueueFile)) {
        $line = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $parts = $line -split '\|', 3
        $n = $parts[0].Trim()
        if ([string]::IsNullOrWhiteSpace($n)) { continue }
        $title = if ($parts.Count -ge 2) { $parts[1].Trim() } else { $n }
        $poster = if ($parts.Count -ge 3) { $parts[2].Trim() } else { "12" }

        $lessonDir = Join-Path $S "lessons\$n"
        $buildDir = Join-Path $lessonDir "build"
        $done = Join-Path $buildDir ".delivered"
        if (Test-Path $done) {
            Write-Host "· 跳过 $n（已交付）"
            continue
        }
        if (-not (Test-Path $buildDir)) { New-Item -ItemType Directory -Force $buildDir | Out-Null }

        Write-Host "== $(Get-Date -Format 'HH:mm') -> $n 节：$title"

        Write-Host "-- clips $n"
        & $PY (Join-Path $S "cine\tools\clips.py") $n --port $Port *> (Join-Path $buildDir "clips.log")
        if ($LASTEXITCODE -ne 0) { Write-Error "裁片段失败：$n（见 clips.log）"; break }

        if ($Full) {
            Write-Host "-- record（整片）$n"
            & $PY (Join-Path $S "cine\tools\record.py") $n --port $Port *> (Join-Path $buildDir "record.log")
            if ($LASTEXITCODE -ne 0) { Write-Error "录制失败：$n（见 record.log）"; break }
        } else {
            Write-Host "-- segment（增量）$n  jobs=$Jobs probe=$probeStr gpu=$Gpu"
            $segArgs = @("--port", "$Port", "--jobs", "$Jobs", "--probe", $probeStr, "--gpu", $Gpu)
            if ($Only) { $segArgs += @("--only", $Only) }
            if ($Frames) { $segArgs += @("--frames", $Frames) }
            if ($Force) { $segArgs += "--force" }
            if ($NoProbe) { $segArgs += "--no-probe" }
            & $PY (Join-Path $S "cine\tools\segment.py") $n @segArgs *> (Join-Path $buildDir "segment.log")
            if ($LASTEXITCODE -ne 0) { Write-Error "分段录制失败：$n（见 segment.log）"; break }
            if ($Frames) {
                Write-Host "（-Frames 只看片段：$buildDir\segments\test_picture.mp4，不出成片、不交付）"
                continue
            }
        }

        Write-Host "-- finish $n"
        & $PY (Join-Path $S "cine\tools\finish.py") $n --port $Port *> (Join-Path $buildDir "finish.log")
        if ($LASTEXITCODE -ne 0) { Write-Error "合成失败：$n（见 finish.log）"; break }

        $src = Join-Path $buildDir "lesson$n.mp4"
        if (-not (Test-Path $src)) { Write-Error "没有找到成片：$src"; break }

        $safeTitle = Convert-SafeName $title
        $dst = Join-Path $OutRoot "${n}_${safeTitle}.mp4"
        Copy-Item -Force $src $dst
        Set-Content -Path $done -Value (Get-Date -Format "s") -Encoding ASCII
        Write-Host "DONE $n -> $dst"
    }
    Write-Host "队列清空"
}
finally {
    Pop-Location
    if ($server -and -not $server.HasExited) {
        Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue
    }
}
