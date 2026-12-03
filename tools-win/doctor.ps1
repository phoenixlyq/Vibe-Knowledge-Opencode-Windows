<#
.SYNOPSIS
  环境自检：确认 Windows 适配版能启动
#>
param(
    [string]$SkillsDir = (Join-Path $env:USERPROFILE ".claude\skills")
)

$ok = 0; $warn = 0; $bad = 0
function Pass($m) { Write-Host "  [OK]   $m" -ForegroundColor Green; $script:ok++ }
function Warn($m) { Write-Host "  [WARN] $m" -ForegroundColor Yellow; $script:warn++ }
function Fail($m) { Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:bad++ }

Write-Host "== 技能目录 =="
foreach ($n in @("vibe-knowledge", "ai-teardown")) {
    $p = Join-Path $SkillsDir $n
    if (Test-Path (Join-Path $p "SKILL.md")) { Pass "$n -> $p" } else { Fail "$n 未安装：$p" }
}

Write-Host "== Python =="
$py = if ($env:CINE_PY) { $env:CINE_PY } else { "python" }
try {
    $v = & $py --version 2>&1
    Pass "$v ($py)"
} catch { Fail "Python 不可用" }

try {
    & $py -c "import numpy, scipy, PIL, playwright, jsonschema" 2>$null
    if ($LASTEXITCODE -eq 0) { Pass "numpy / scipy / pillow / playwright / jsonschema" }
    else { Fail "缺少 Python 依赖（运行 install.ps1）" }
} catch { Fail "缺少 Python 依赖" }

try {
    & $py -c "from playwright.sync_api import sync_playwright" 2>$null
    if ($LASTEXITCODE -eq 0) { Pass "playwright 模块" } else { Fail "playwright 模块不可用" }
} catch { Fail "playwright 模块不可用" }

Write-Host "== 外部工具 =="
if (Get-Command ffmpeg -ErrorAction SilentlyContinue) {
    $fv = (& ffmpeg -version 2>&1 | Select-Object -First 1)
    Pass "ffmpeg：$fv"
} else { Fail "ffmpeg 不在 PATH（安装：winget install Gyan.FFmpeg）" }

if (Get-Command ffprobe -ErrorAction SilentlyContinue) { Pass "ffprobe" } else { Fail "ffprobe 不在 PATH" }

if (Get-Command whisper-cli -ErrorAction SilentlyContinue) {
    Pass "whisper-cli（逐字对齐会用它）"
} else {
    Warn "whisper-cli 未安装：配音仍可出片，但逐字时间会按字数均分（精度下降）"
}
if ($env:WHISPER_MODEL) {
    if (Test-Path $env:WHISPER_MODEL) { Pass "WHISPER_MODEL=$env:WHISPER_MODEL" } else { Warn "WHISPER_MODEL 指向的文件不存在" }
}

Write-Host "== MiMo 配置 =="
$key = $env:MIMO_API_KEY
$file = Join-Path $env:USERPROFILE ".config\ai-teardown\mimo.env"
if (-not $key -and (Test-Path $file)) {
    $line = Get-Content $file | Where-Object { $_ -match '^MIMO_API_KEY=' } | Select-Object -First 1
    if ($line) { $key = ($line -split '=', 2)[1].Trim() }
}
if ($key) { Pass "MiMo Key 已配置（长度 $($key.Length)）" } else { Warn "MiMo Key 未配置：运行 tools-win\set-mimo-key.ps1" }

Write-Host "== 工作区 =="
if ($env:VK_WS) {
    if (Test-Path $env:VK_WS) { Pass "VK_WS=$env:VK_WS" } else { Warn "VK_WS 目录还不存在：$env:VK_WS（跑 new-film.ps1 会自动建）" }
} else { Warn "未设置 VK_WS（默认 ~/Desktop/vibe-knowledge）" }

Write-Host ""
Write-Host "结果：OK=$ok  WARN=$warn  FAIL=$bad"
if ($bad -gt 0) { exit 1 }
