# Vibe 知识大赏 · Windows + opencode 版

「Vibe知识大赏」精品知识短片工作室的 **Windows + opencode 适配版**。原 skill 以 macOS 为主，本仓库把主链路改成 PowerShell + Windows 可跑，并记录了实测踩到的坑与修复。

一期 = 母版 × 风格 × 手法 × 档位；基础档 0 积分（代码绘制 + 小米 MiMo 配音 + 默认 BGM）。

## 状态

- 基础档主链路已跑通：新建 → 配音 → 编 film.js → 录制 → 混音 → 质检 → 交付。
- 实测成片：6 段 / 848 字 / 51.28 秒 / 1080p60 / 响度 −13.9 LUFS / 真峰 −1.3 dBTP。
- 详细 Windows 修复与复发检查见 [`tools-win/README-win-fixes.md`](tools-win/README-win-fixes.md)。

## 依赖

| 依赖 | 说明 |
|---|---|
| Python 3.11 | 建议独立 venv：`%USERPROFILE%\.venvs\cine`，装 numpy / scipy / pillow / playwright |
| ffmpeg / ffprobe | 录制、混音、质检、BGM 裁剪 |
| Playwright Chromium | 渲染时驱动页面 |
| MiMo 密钥 | `%USERPROFILE%\.config\ai-teardown\mimo.env`，TTS 用 |
| ai-teardown skill | cine 引擎与 `tts_mimo.py` 的来源；本仓库不重复打包引擎 |

可选：whisper.cpp（逐字时间轴）、earshot（代码音效）、Renoise MCP（增强档生图/视频）。

## 快速开始（PowerShell）

```powershell
# 1. 新建一期（A–F 母版）
powershell -File .\tools-win\new-film.ps1 -Id 01 -Template E -Title "售后包裹录像"

# 2. 写 facts.md / narration.json / film.js 后配音
powershell -File .\tools-win\voice.ps1 -Lesson 01

# 3. 渲染（必须后台跑，1080p60 约 25 分钟；前台命令会超时误杀）
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"$PWD\examples\vk\cine\tools\queue.ps1" -WindowStyle Hidden

# 4. 质检
powershell -File .\tools-win\qa.ps1 -Video .\workspace\output\01_片名.mp4
```

工作区默认 `$env:VK_WS`（本机 `D:\Vibe知识大赏\workspace`），可通过环境变量覆盖。

## 目录

```
SKILL.md                  主说明（含 Windows 适配段）
CHANGELOG.md              版本记录
kit/                      know.js 等组件模板
references/               母版、精品标准、时长、风格、踩坑清单等
styles/                   44 套风格（STYLE.md + still.jpg + 样片源码）
templates/                旁白骨架、film.js 骨架、facts/assets 模板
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

- `assets/music/vibe-bgm.m4a` 是用户指定的默认 BGM（112.9 BPM，160 秒），仅随 skill 附带；公开分发/商用前请自行确认授权。
- `assets/voice/default-voice-ref.wav` 是默认音色参照，用于 MiMo 克隆；请勿用于冒充真人。

## 许可

代码部分可自由改编；风格样片与第三方素材（字体、图标、音乐）遵循各自许可，商用前自行核对。
