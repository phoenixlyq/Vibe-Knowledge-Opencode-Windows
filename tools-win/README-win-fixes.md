# Windows + opencode 修复记录（vibe-knowledge）

> 这是 Windows 适配副本的「踩坑 → 已修 / 仍缺」清单。skill 更新后如果问题复发，照这里重新打补丁。
> 环境：Windows 10/11 + PowerShell 5.1 + Python 3.11（`%USERPROFILE%\.venvs\cine`）+ Node/opencode。

## 一、已修：UTF-8 编码（最重要）

### 症状
- MiMo 配音报 `{'code':'400','message':'Invalid JSON in request body'}`
- `qa.py` 报 `UnicodeDecodeError: 'gbk' codec can't decode ...` 或 `TypeError: expected string or bytes-like object, got 'NoneType'`
- 其他脚本读 ffprobe / ffmpeg 输出时偶发乱码、解析失败

### 根因
`subprocess.run(..., text=True)` 在 Windows 默认用系统 locale（GBK）编码 stdin、解码 stdout。中文 body 发出去就不是合法 UTF-8 JSON；ffmpeg 输出里的非 GBK 字节也解不了。

### 修法
所有读 curl / ffmpeg / ffprobe / OCR 输出的调用，统一加：

```python
capture_output=True, text=True, encoding="utf-8", errors="replace"
```

已修文件（9 个，共 12 处）：

| 文件 | 位置 |
|---|---|
| `engine/scripts/tts_mimo.py` | 请求体 + ffprobe |
| `vibe-knowledge/tools/qa.py` | ebur128 / freezedetect / ffprobe / OCR |
| `workspace/examples/vk/scripts/clip2frames.py` | ffprobe |
| `vibe-knowledge/tools/cover_first.py` | ffprobe |
| `workspace/examples/vk/scripts/fx_render.py` | ffprobe ×2 |
| `workspace/examples/vk/scripts/make_lesson.py` | ffmpeg |
| `workspace/examples/vk/scripts/mix.py` | ×2 |
| `workspace/examples/vk/scripts/tts.py` | curl |
| `workspace/examples/vk/scripts/voice_audition.py` | curl |

### 复发检查（skill 更新后跑一次）
```powershell
python -c "import glob,os; [print(os.path.basename(p),i+1) for r in [r'C:\Users\phoen\.claude\skills\vibe-knowledge\tools',r'C:\Users\phoen\.claude\skills\ai-teardown\engine\scripts',r'D:\Vibe知识大赏\workspace\examples\vk\scripts'] for p in glob.glob(os.path.join(r,'**','*.py'),recursive=True) for i,l in enumerate(open(p,encoding='utf-8',errors='replace').read().splitlines()) if 'text=True' in l and 'encoding' not in ' '.join(open(p,encoding='utf-8',errors='replace').read().splitlines()[max(0,i-1):i+2])]"
```
没有输出 = 干净；有输出就照上表补 `encoding="utf-8", errors="replace"`。

## 二、配音：`--qa` 是可选，别让它拖垮整条链

- `-Qa` 会额外调一次 ASR 回读，**单独计费**。余额不足时会报 `402 Insufficient account balance`，但此时 6 段 `.wav` 往往已经合成成功。
- 正确做法：`voice.ps1 -Lesson 02`（不带 `-Qa`），`.key` 命中会复用已有 wav，只补 `timings.json`。
- 想回读质检且余额充足，再单独加 `-Qa`。

## 三、渲染：分段增量，改一段不用整片重跑

- 1080p60 的瓶颈是逐帧截图：51 秒成片约 25–30 分钟（纯软件渲染）。默认已改成 **分段增量**：按 8 秒切段、段级缓存、探针校验，改哪段只重渲哪段。
- 明确知道改了哪几拍，用 `-Only` 最快（跳过探针）：
  ```powershell
  powershell -File $env:VK_WS\examples\vk\cine\tools\queue.ps1 -Only B05,B07
  ```
- 不要用前台命令等整片渲染，shell 超时会连子进程一起杀掉。后台启动 + 轮询 `segment.log`（不是 record.log）：
  ```powershell
  Start-Process -FilePath "powershell.exe" -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"$env:VK_WS\examples\vk\cine\tools\queue.ps1" -WindowStyle Hidden
  $b="$env:VK_WS\examples\vk\lessons\02\build"
  while(-not (Test-Path "$b\.delivered")){ Get-Content "$b\segment.log" -Tail 1; Start-Sleep 30 }
  ```
- 默认 `--gpu auto`：Windows 先试 D3D11（核显实测约快 2 倍），失败自动切软件渲染。切换 GPU 后第一次会整片重渲。
- 分段增量每段独立落盘，中断重跑只补没完成的段；`-Full` 的整片模式仍没有断点续录。
- 详细原理、参数、实测速度见 `references/15-incremental.md`。
- 渲染前清掉 8964 残留服务：
  ```powershell
  Get-CimInstance Win32_Process -Filter "Name='python.exe'" |
    Where-Object { $_.CommandLine -like '*http.server 8964*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
  ```

## 四、抽帧：取「动作完成后」

`stills.py` / `qa.py` 抽在拍头会抽到刚起笔的空黑板。取每拍末尾前 0.5–0.7 秒，例如：

```powershell
& $env:CINE_PY cine\tools\stills.py 02 lessons\02\stills\sheet.png B01+5.8 B02+7.8 B03+7.8 B04+6.8 B05+5.9 B06+10
```

或一次多抽 early / late 两张对照。

## 五、仍缺的能力（不是 bug，是可选）

| 能力 | 状态 | 影响 | 补法 |
|---|---|---|---|
| OCR 回读 | ❌ 无 swiftc | qa 不能自动核对上屏文字 | 接 PaddleOCR 或 Windows.Media.Ocr |
| whisper 逐字 | ❌ 未装 | 时间轴按字数均分，卡点精度低 | 装 whisper.cpp，设 `WHISPER_CLI` |
| earshot 音效 | ❌ 未装 | film.js 只能留空 `sfx` | 不写 earshot 条目即可 |
| Renoise 增强档 | ⚠️ 未配远程 MCP | 只能做基础档 | 按 `opencode.renoise.example.jsonc` 接入 |
| fit_bgm `--help` | ⚠️ 会崩 | 不能查帮助 | 按 `--lesson <L> --tail 2.5` 用 |

## 六、确认 1：先问「对外发布 / 内部培训」

- **对外发布**（抖音知识区）：走 6 种母版，钩子 / 反转 / 出处叙事。
- **内部培训**（仓库、客服、操作讲解）：不要套母版。直接「几种情况 × 每步怎么干 + 注意什么 + 一屏清单」，1–2 分钟。
- 本次第一版按「知识鉴赏闯关片」做，被打回，第二版改直讲 6 段才通过。

## 七、本次成片参数（可作基准）

- 6 段 / 848 字 → 旁白 48.78s + 尾卡 2.5s = 51.28s
- 1080p60 / h264 / AAC 48k 双声道
- 响度 −13.9 LUFS / 真峰 −1.3 dBTP / 无 >3s 静止 / BGM 相关 0.26
- 录制约 25 分钟（3077 帧）
