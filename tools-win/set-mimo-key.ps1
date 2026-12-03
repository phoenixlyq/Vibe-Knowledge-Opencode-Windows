<#
.SYNOPSIS
  交互式写入 MiMo API Key（不回显、不落日志）
.DESCRIPTION
  写入 %USERPROFILE%\.config\ai-teardown\mimo.env，格式：
    MIMO_API_KEY=sk-xxxxx
    MIMO_BASE_URL=https://api.xiaomimimo.com/v1
  注意：Token Plan 的 tp-/ttp- Key 需要把 BaseUrl 换成控制台给的地址。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File set-mimo-key.ps1
#>
param(
    [string]$BaseUrl = "https://api.xiaomimimo.com/v1",
    [switch]$SkipVerify
)

$ErrorActionPreference = "Stop"

$sec = Read-Host "粘贴 MiMo API Key（sk-...，输入不回显）" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
try {
    $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}

$key = $key.Trim().Trim('"').Trim("'")
if ([string]::IsNullOrWhiteSpace($key) -or -not $key.StartsWith("sk-")) {
    throw "Key 看起来不对：应以 sk- 开头（Token Plan 的 tp-/ttp- 需要另配 BaseUrl）"
}

$dir = Join-Path $env:USERPROFILE ".config\ai-teardown"
New-Item -ItemType Directory -Force $dir | Out-Null
$file = Join-Path $dir "mimo.env"
$content = "MIMO_API_KEY=$key`r`nMIMO_BASE_URL=$BaseUrl`r`n"
# ASCII 避免 PowerShell 5.1 的 UTF-8 BOM 影响第一行解析
Set-Content -Path $file -Value $content -Encoding ASCII -NoNewline

# 收紧 ACL（可选；失败不阻断）
try {
    & icacls $file /inheritance:r /grant:r "${env:USERNAME}:F" | Out-Null
} catch { }

Write-Host "已写入：$file"

if (-not $SkipVerify) {
    Write-Host "验证 Key ..."
    try {
        $r = Invoke-RestMethod -Uri "$BaseUrl/models" -Headers @{ Authorization = "Bearer $key" } -TimeoutSec 30
        Write-Host "OK：Key 可用，返回 $($r.data.Count) 个模型"
    } catch {
        Write-Warning "验证失败（可能 BaseUrl/网络/额度问题）：$($_.Exception.Message)"
        Write-Host "文件已写入，可稍后重试或检查平台控制台。"
    }
}
