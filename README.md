# Vibe 知识大赏 · Windows + opencode 版

「Vibe知识大赏」精品知识短片工作室的 **Windows + opencode 自包含版**。原 skill 以 macOS 为主，本仓库把主链路改成 PowerShell + Windows 可跑，并把 cine 引擎、配音脚本、字体一起打包进来——**clone 下来装好 Python 依赖就能用，不需要另外安装 ai-teardown**。

一期 = 母版 × 风格 × 手法 × 档位；基础档 0 积分（代码绘制 + 小米 MiMo 配音 + 默认 BGM）。

## 状态

- 基础档主链路已跑通：新建 → 配音 → 编 film.js → 录制 → 混音 → 质检 → 交付。
- 实测成片：6 段 / 848 字 / 51.28 秒 / 1080p60 / 响度 −13.9 LUFS / 真峰 −1.3 dBTP。
- 详细 Windows 修复与复发检查见 [`tools-win/README-win-fixes.md`](tools-win/README-win-fixes.md)。

## 依赖

| 依赖 | 说明 |
|---|---|
| Python 3.10+ | 建议独立环境 `%USERPROFILE%\.venvs\cine`，`setup.ps1` 会自动建 |
| ffmpeg / ffprobe | 录制、混音、质检、BGM 裁剪（需系统安装一次） |
| Playwright Chromium | 渲染时驱动页面，`setup.ps1` 会自动装 |
| MiMo 密钥 | `%USERPROFILE%\.config\ai-teardown\mimo.env`，TTS 用 |
| 引擎 | 已内置 `engine/`（cine 渲染 + `tts_mimo.py` + 字体），无需另装 ai-teardown |

可选：whisper.cpp（逐字时间轴）、earshot（代码音效）、Renoise MCP（增强档生图/视频）。

## 快速开始（PowerShell）

```powershell
# 1. 拉仓库
git clone https://github.com/phoenixlyq/Vibe-Knowledge-Opencode-Windows.git
cd Vibe-Knowledge-Opencode-Windows

# 2. 一键装依赖（Python 环境 + Playwright Chromium + 自检）
powershell -ExecutionPolicy Bypass -File .\setup.ps1
# 新开终端时先设：$env:CINE_PY = "$env:USERPROFILE\.venvs\cine\Scripts\python.exe"

# 3. 新建一期（A–F 母版）
powershell -File .\tools-win\new-film.ps1 -Id 01 -Template E -Title "售后包裹录像"

# 4. 写 facts.md / narration.json / film.js 后配音
powershell -File .\tools-win\voice.ps1 -Lesson 01

# 5. 渲染（必须后台跑，1080p60 约 25 分钟；前台命令会超时误杀）
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"$PWD\examples\vk\cine\tools\queue.ps1" -WindowStyle Hidden

# 6. 质检
powershell -File .\tools-win\qa.ps1 -Video .\workspace\output\01_片名.mp4
```

工作区默认 `$env:VK_WS`（本机 `D:\Vibe知识大赏\workspace`），也可用 `-Workspace` 指定；首次新建会自动建工作区并拷入引擎。

## 升级已有工作区（旧版建的系列）

新 clone 的仓库只影响**新建**的系列；已经用旧版建好的 `workspace\examples\vk` 不会自动更新。跑一次：

```powershell
powershell -File .\tools-win\upgrade-series.ps1
```

它只同步 `cine\engine`、`cine\tools`（含分段增量渲染），备份旧文件到 `cine\_backup_<时间>/`；`lessons/`、`assets/`、`queue.txt` 不动。升级后第一次渲染会按新引擎指纹重建段缓存，之后改一段只重渲一段。

## 目录

```
SKILL.md                  主说明（含 Windows 适配段）
CHANGELOG.md              版本记录
setup.ps1                 一键装依赖（Python 环境 + Chromium + 自检）
engine/                   内置 cine 引擎、tts_mimo.py、字体、图标（clone 即用）
kit/                      know.js 等组件模板
references/               母版、精品标准、时长、风格、踩坑清单等
styles/                   44 套风格（STYLE.md + still.jpg + 样片源码）
templates/                旁白骨架、film.js 骨架、facts/assets 模板、series-cine 系列模板
tools/                    推荐、时长、配音后期、BGM、质检、封面等
tools-win/                Windows 包装脚本 + 修复记录
assets/                   默认 BGM、默认音色、图标等
```

## 已知缺口（非阻塞）

- **OCR 回读**：Windows 无 swiftc，`qa.py` 自动跳过 OCR，上屏文字需人工对 `facts.md`。
- **whisper 逐字**：未装时时间轴按字数均分，卡点精度下降。
- **earshot 音效**：未装时不写 `sfx` 条目，仅保留 BGM。
- **Renoise 增强档**：需自行接入远程 MCP。

## 素材说明

- `assets/music/vibe-bgm.m4a` 是用户指定的默认 BGM（112.9 BPM，160 秒），仅随仓库附带；公开分发/商用前请自行确认授权。
- `assets/voice/default-voice-ref.wav` 是默认音色参照，用于 MiMo 克隆；请勿用于冒充真人。

## 许可

代码部分可自由改编；风格样片与第三方素材（字体、图标、音乐）遵循各自许可，商用前自行核对。
