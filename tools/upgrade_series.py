#!/usr/bin/env python3
"""把仓库 engine/cine 的新版渲染工具同步到已存在的工作区系列。

只动 cine/engine 与 cine/tools，保留 lessons/、assets/、queue.txt；覆盖前备份到 cine/_backup_<时间>/。
用法（在 clone 的发布仓库根目录跑）：
  python tools/upgrade_series.py D:\\Vibe知识大赏\\workspace\\examples\\vk
  # 或：powershell -File tools-win/upgrade-series.ps1
"""
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]     # 发布仓库根（自带 engine/）
REL = [
    "cine/engine/core.js",
    "cine/engine/know.js",
    "cine/engine/narr.js",
    "cine/engine/ui.js",
    "cine/engine/util.js",
    "cine/engine/post.js",
    "cine/engine/glsl.js",
    "cine/tools/browser.py",
    "cine/tools/record.py",
    "cine/tools/stills.py",
    "cine/tools/queue.ps1",
    "cine/tools/finish.py",
    "cine/tools/segment.py",
]


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sd = Path(sys.argv[1]).expanduser().resolve()
    if not (sd / "cine").exists():
        sys.exit(f"不是 cine 系列目录：{sd}")
    src = ROOT / "engine"
    if not (src / "cine/engine/core.js").exists():
        sys.exit(f"仓库里没有 engine/cine：{src}（请在 clone 的发布仓库里运行）")

    bak = sd / "cine" / f"_backup_{time.strftime('%Y%m%d_%H%M%S')}"
    for rel in REL:
        a = sd / rel
        if a.exists():
            b = bak / rel
            b.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(a, b)

    for rel in REL:
        a = src / rel
        if not a.exists():
            print("skip（仓库没有）", rel)
            continue
        b = sd / rel
        b.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(a, b)
        print("sync", rel)

    # know.js 在仓库里是 kit/know.js（engine 模板不含）
    kit = ROOT / "kit/know.js"
    if kit.exists():
        shutil.copy2(kit, sd / "cine/engine/know.js")
        print("sync kit/know.js -> cine/engine/know.js")

    # 覆盖 finish.py 后重新打补丁（music 相对路径 / earshot / 强制 BGM）
    sys.path.insert(0, str(ROOT / "tools"))
    import new_film
    new_film.patch_tools(sd)
    new_film.patch_finish(sd)
    import patch_earshot
    patch_earshot.patch(sd)
    import bgm_force
    bgm_force.patch(sd)

    print(f"备份：{bak}")
    print("完成。旧段缓存会按新引擎指纹失效，第一次渲染会重建；之后改一段只重渲一段。")


if __name__ == "__main__":
    main()
