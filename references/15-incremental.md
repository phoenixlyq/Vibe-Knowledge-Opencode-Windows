# 15 · 分段增量渲染（改一段只重渲一段）

> 解决的问题：以前改 film.js 里一个字，`record.py` 就从片头重录到片尾。1080p60 在 Windows 核显上一分钟成片要 25–55 分钟，改十次就是几小时。
>
> 关键前提：cine 的每一帧都是 `seek(t)` 算出来的，**同一个 t 渲两次 0 像素差**、不依赖上一帧（见 10-cine.md「film.js 契约」）。所以任意帧区间都能单独渲染、单独缓存、最后拼起来。

## 一句话用法

```powershell
# 默认：分段增量 + 探针校验（改哪段只重渲哪段）
powershell -File <skill>\tools-win\render.ps1

# 明确知道改了哪几拍：跳过探针，直接重渲覆盖的段（最快）
powershell -File <skill>\tools-win\render.ps1 -Only B05,B07

# 只想看某 8 秒的效果：不覆盖正式 picture.mp4
powershell -File <skill>\tools-win\render.ps1 -Frames 0:480

# 换引擎/大改：无视缓存全部重渲
powershell -File <skill>\tools-win\render.ps1 -Force

# 排查问题：回到旧的整片录制
powershell -File <skill>\tools-win\render.ps1 -Full
```

也可以绕过队列直接跑某一期：

```powershell
$env:PYTHONIOENCODING="utf-8"
& $env:CINE_PY "$env:VK_WS\examples\vk\cine\tools\segment.py" 02 --only B05,B07
& $env:CINE_PY "$env:VK_WS\examples\vk\cine\tools\segment.py" 02 --frames 96:144 --dry-run
& $env:CINE_PY "$env:VK_WS\examples\vk\cine\tools\segment.py" 02 --jobs 1 --seg 8 --probe 1.0
```

`queue.ps1` 的对应参数：`-Only` `-Frames` `-Force` `-NoProbe` `-Jobs` `-Probe` `-Gpu` `-Full`。

## 它是怎么判断「哪段变了」的

1. **固定网格切段**：从 `__film.from` 起每 8 秒一段（`--seg` 可调），边界对齐到帧。不用镜头边界，所以改 film.js 不会打乱分段。
2. **段级缓存**：每段单独渲成 `build/segments/seg_<起帧>-<止帧>.mp4`，完成即落盘，中断不丢进度。
3. **探针校验**：重渲前在每段内每 1 秒抽一帧（缩到 96×54 灰度），和上次缓存的同帧比对，平均差 > 2 灰阶才算「变了」。只有变了的段才重渲。
   - 抽帧用的是真实 `seek(t)` + 截图，所以字幕、动画、配图、颜色变化都能看出来；只改注释、改不参与画面的代码 → 0 段重渲。
4. **拼接**：全部段就绪后 `ffmpeg -f concat -c copy` 拼成 `picture.mp4`，并校验总帧数 = 各段帧数之和；不符自动回退重编码拼接。
5. **渲染后刷新探针**：刚渲完的段会重新抽一遍探针存进 manifest，下次直接命中。

缓存清单：`build/segments/manifest.json`（每段帧区间 + 探针缩略图 + 引擎参数指纹）。

## 缓存什么时候失效

| 变化 | 结果 |
|---|---|
| 改 film.js 画面 / 字幕 / 配图 | 探针发现变化，只重渲脏段 |
| 改 film.js 注释、不参与渲染的代码 | 探针全命中，0 段重渲 |
| 改 narration.json / 重新配音（timings 变） | 字幕和卡点变，探针发现变化 |
| 改引擎（core/post/ui/know…）、record.py、`--crf/--preset/--seg/--gpu` | 参数指纹变，全部重渲 |
| 换 GPU（d3d11 ↔ swiftshader） | 参数指纹变，全部重渲（不同 GPU 渲染像素可能不同） |

旧段文件不会自动删；换分段参数（`--seg`）后想清空间，手动删 `build/segments/` 即可。

## 速度（本机实测：i5-12500H + Intel Iris Xe，132.8 秒 / 17 段）

| 场景 | 耗时 |
|---|---|
| 软件渲染（默认旧行为）整片 | 约 50–55 分钟 |
| D3D11 单段 480 帧 | 92 秒（5.2 帧/秒） |
| D3D11 整片 17 段（串行，含 17 次浏览器启动） | 约 26–30 分钟 |
| 改 1 段后重渲（含探针/刷新/拼接） | 约 2 分钟 |
| 什么都没改，复跑 2 段（探针 + 拼接） | 约 30 秒 |
| 改注释，复跑 2 段 | 约 18 秒，0 重渲 |

结论：**首次全片仍然要几十分钟（这是 1080p60 逐帧截图的性质），但「改一点」从 50 分钟降到 2 分钟**。真正省时间的是反复修改的阶段。

`finish.py` 也顺手提速了：没有冷开场拼接、没有案例片段时，视频流直接 `-c:v copy`，不再把整片重编码（省掉几分钟，还少一代编码损失）。

## GPU 与并行

- `--gpu auto`（默认）：Windows 先试 `--use-angle=d3d11 --enable-gpu`（核显实测快约 2 倍）；页面加载超时、段黑屏、帧数不对时，自动切 `swiftshader` 整轮重跑。
- `--gpu d3d11` / `--gpu swiftshader`：强制指定。强制 d3d11 失败不会自动回退。
- `--gpu default`：用 `browser.py` 的原默认（Windows 是 swiftshader）。
- **并行（`--jobs 2`）在核显/软件渲染下不建议**：两个浏览器实例会互相抢 GPU/CPU，实测两个段各 400 秒，总吞吐还不如单实例。默认 1。独显机器可以试 2。

## 边界与坑

- **探针是抽样校验**：极小概率漏掉只存在于两帧之间的改动。规避：明确改了哪拍用 `--only`；需要更密用 `--probe 0.5`；不放心就 `--force`。
- **段边界落在 `film.blur` 里没关系**：运动模糊按绝对 t 采子帧，不跨帧累积状态。
- **换 GPU 后必须整片重渲**：不同后端渲染的像素可能有细微差异，混拼会看出色差/锯齿不一致。参数指纹会强制全失效。
- **`--frames` 只拼测试片段**，输出 `build/segments/test_picture.mp4`，不会覆盖正式 `picture.mp4`，也不会让 `finish.py` 用到短片段。
- **旧系列升级**：`segment.py` / 新版 `queue.ps1` 需要手动拷进 `<系列>/cine/tools/`；`new_film.py` 建新系列时已自动带上。升级后第一次跑会全部重渲（引擎指纹变）。
- **`picture.mp4` 以前中断会变 0 字节**：现在每段独立落盘，重跑只补没完成的段。
