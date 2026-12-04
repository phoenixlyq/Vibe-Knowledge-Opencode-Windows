# 更新记录

## 2026-12-04 · 分段增量渲染（改一段只重渲一段）

- 新增 `cine/tools/segment.py`：按 8 秒切段 + 段级缓存 + 探针校验 + concat 拼接；改一段只重渲一段，每段落盘、断了不丢进度。
- `core.js` 暴露 `__film.shots`；`record.py` 支持 `--from-frame/--to-frame/--preset`，并把 seek + `__vk.wait()` 合成一次往返。
- `queue.ps1` 默认走 segment（`-Only`/`-Frames`/`-Force`/`-NoProbe`/`-Jobs`/`-Gpu`/`-Full`）；`tools-win/render.ps1` 透传参数。
- `finish.py`：没有 COLD_SRC、没有 clips 时视频流直接 `-c:v copy`，不再整片重编码。
- 实测（132.8 秒 / 17 段，i5-12500H + Iris Xe）：D3D11 单段 480 帧 92 秒；改 1 段约 2 分钟；无改动复跑约 30 秒；只改注释 0 段重渲。首次全片约 26–30 分钟。
- 新增 `references/15-incremental.md`；`new_film.py` 给老系列补装 `segment.py`。
- 新增 `tools-win/upgrade-series.ps1`：把新版 cine 渲染工具同步到已存在的工作区系列（保留 lessons/assets/queue.txt，覆盖前备份）。

## 2026-10-28（下午）· BGM 强制

- BGM 音量：说话时比人声低 10 dB（先定 14 dB，用户要求「高一点」改为 10）。唯一换曲口子：`bgm: true, user_request: "用户原话"`。
- 每条视频都必须有 vibe-bgm：新增 tools/bgm_force.py，钩进 finish.py。没放就自动补；其他整段配乐停用；音量按人声校准；写 build/bgm.json。
- new_film.py 建工作区时自动打钩子；qa.py 新增 BGM 检测（跟原曲开头做相关），没有就报 ⚠⚠。

## 2026-10-28 · 第 04 期 B 版《没有冰箱》沉淀

- **时长由用户定**：新增 references/13-duration.md 和 tools/duration.py。五项复杂度打分（概念数、前置知识、因果链、证据密度、分歧 / 反转），分四档（速览 / 精讲 / 标准 / 深挖），每档写清字数、拍数、细腻度、能讲到什么、要砍掉什么；推荐档排第一；用户选的档跟复杂度差两级以上会提醒。确认 1 加上「时长」这一问。
- **封面接成开头帧**：新增 tools/cover_first.py（默认停 0.5 秒，--hold 可调；带限幅，防 AAC 峰值超标）。05-publish.md 改成「封面直接做成片的开头帧」。
- **质检报冻结**：qa.py 会报 >3 秒的静止画面，>10 秒判定为录制出事。
- **know.js 新组件**：`stamp`（印章）、`cutaway`（线稿剖面图，用来替代画不准的 AI 器物图）、`tokens`（一排方块，可化掉）。
- **渲染队列安全**：queue.txt 只能追加；已有 queue.sh 在跑就不再起第二个（SKILL.md 常用命令已改）。
- **踩坑清单**：新增 references/14-pitfalls.md，按生成、配音、编排、渲染、交付五个环节整理。
