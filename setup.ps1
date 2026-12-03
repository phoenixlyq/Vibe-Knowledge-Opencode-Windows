<#
.SYNOPSIS
  一键安装/修复 Windows 依赖（Python 环境 + Playwright Chromium + 自检）
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File setup.ps1
  powershell -ExecutionPolicy Bypass -File setup.ps1 -SkipBrowser
#>
param(
    [string]$Venv = (Join-Path $env:USERPROFILE ".venvs\cine"),
    [switch]$SkipBrowser
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

function Info($m) { Write-Host "· $m" }
function Ok($m) { Write-Host "  [OK] $m" -ForegroundColor Green }
function Bad($m) { Write-Host "  [FAIL] $m" -ForegroundColor Red }

Write-Host "== Vibe 知识大赏 · Windows 依赖安装 =="
Info "项目目录：$root"

# 1. Python
$pyCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $pyCmd) {
    Bad "找不到 python。请先安装 Python 3.10+，安装时勾选 Add Python to PATH。"
    exit 1
}
Ok "Python：$(& python --version 2>&1)"

# 2. venv
$vpy = Join-Path $Venv "Scripts\python.exe"
if (-not (Test-Path $vpy)) {
    Info "创建 Python 环境：$Venv"
    python -m venv $Venv
}
if (-not (Test-Path $vpy)) {
    Bad "Python 环境创建失败：$Venv"
    exit 1
}
Ok "Python 环境：$vpy"

# 3. pip 依赖
Info "安装 numpy / scipy / pillow / playwright / jsonschema ..."
& $vpy -m pip install --upgrade pip | Out-Null
& $vpy -m pip install numpy scipy pillow playwright jsonschema
if ($LASTEXITCODE -ne 0) {
    Bad "pip 安装失败，检查网络后重试。"
    exit 1
}
Ok "Python 依赖已安装"

# 4. Playwright Chromium
if ($SkipBrowser) {
    Write-Host "  [WARN] 已跳过 Chromium 安装；渲染前需手动跑：$vpy -m playwright install chromium" -ForegroundColor Yellow
} else {
    Info "安装 Playwright Chromium（约 150MB，第一次会慢）..."
    & $vpy -m playwright install chromium
    if ($LASTEXITCODE -ne 0) {
        Bad "Chromium 安装失败；稍后可手动跑：$vpy -m playwright install chromium"
    } else {
        Ok "Playwright Chromium 已安装"
    }
}

# 5. ffmpeg
if (Get-Command ffmpeg -ErrorAction SilentlyContinue) {
    $fv = (& ffmpeg -version 2>&1 | Select-Object -First 1)
    Ok "ffmpeg：$fv"
} else {
    Write-Host "  [WARN] 没找到 ffmpeg。二选一安装：" -ForegroundColor Yellow
    Write-Host "         winget install Gyan.FFmpeg"
    Write-Host "         或下载 https://www.gyan.dev/ffmpeg/builds/ 解压后把 bin 目录加到 PATH"
}

# 6. MiMo key（只检查，不阻塞）
$envFile = Join-Path $env:USERPROFILE ".config\ai-teardown\mimo.env"
if (Test-Path $envFile) {
    Ok "MiMo key 文件：$envFile"
} else {
    Write-Host "  [WARN] 还没有 MiMo key。配音前跑：" -ForegroundColor Yellow
    Write-Host "         powershell -File .\tools-win\set-mimo-key.ps1"
}

# 7. 收尾：设置本次会话的 CINE_PY 并自检
$env:CINE_PY = $vpy
Write-Host ""
Info "本次会话已设置 CINE_PY。以后新开终端请先执行："
Write-Host "  `$env:CINE_PY = `"$vpy`""
Write-Host ""
Info "运行环境自检 ..."
& powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "doctor.ps1")
Write-Host ""
Write-Host "完成。下一步：" -ForegroundColor Green
Write-Host "  powershell -File .\tools-win\new-film.ps1 -Id 01 -Template E -Title `"我的第一期`""
exit $LASTEXITCODE
