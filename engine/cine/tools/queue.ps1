<#
.SYNOPSIS
  Windows 版 cine 渲染队列（替代 queue.sh）
.DESCRIPTION
  逐行处理 cine/queue.txt（课号|标题|封面秒），依次执行：
    clips.py -> record.py -> finish.py -> 复制成片到 $env:VK_WS\output
  用法：
    powershell -ExecutionPolicy Bypass -File queue.ps1
    powershell -ExecutionPolicy Bypass -File queue.ps1 -Port 8964
#>
param(
    [int]$Port = 8964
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
try {
    $probe = Test-NetConnection -ComputerName 127.0.0.1 -Port $Port -InformationLevel Quiet -WarningAction SilentlyContinue
} catch {
    $probe = $false
}
if (-not $probe) {
    $server = Start-Process -FilePath $PY `
        -ArgumentList @("-m", "http.server", "$Port", "--bind", "127.0.0.1") `
        -WorkingDirectory $S -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 1
    Write-Host "静态服务器：http://127.0.0.1:$Port （PID $($server.Id)）"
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

try {
    Push-Location $S
    foreach ($line in Get-Content $QueueFile -Encoding UTF8) {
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

        Write-Host "-- record $n"
        & $PY (Join-Path $S "cine\tools\record.py") $n --port $Port *> (Join-Path $buildDir "record.log")
        if ($LASTEXITCODE -ne 0) { Write-Error "录制失败：$n（见 record.log）"; break }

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
