#!/usr/bin/env python3
"""讲解课逐帧录制：python record.py <课号> [--from 秒] [--to 秒] [--from-frame N] [--to-frame N]
                                         [--out 文件名] [--port 8964] [--crf 18] [--preset slow]
从冷开场之后（film.COLD）渲到旁白结束；film.blur 里的时间段做子帧运动模糊。输出 lessons/<课号>/build/picture.mp4

--from-frame / --to-frame 用整数帧号（to 不含），给 segment.py 分段渲染用，避免浮点秒换算误差。
--preset 默认 slow（母版）；分段增量渲染时 segment.py 会传 veryfast + 更低的 CRF。
"""
import io
import subprocess
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

from browser import launch

ROOT = Path(__file__).resolve().parent.parent.parent
FPS = 60


def arg(name, default):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


def main():
    lesson = sys.argv[1]
    port, crf, preset = arg("--port", "8964"), arg("--crf", "18"), arg("--preset", "slow")
    out = ROOT / "lessons" / lesson / "build" / arg("--out", "picture.mp4")
    out.parent.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as p:
        b = launch(p)
        pg = b.new_page(viewport={"width": 1920, "height": 1080})
        errs = []
        pg.on("pageerror", lambda e: errs.append(str(e)))
        pg.goto(f"http://127.0.0.1:{port}/cine/index.html?lesson={lesson}&capture")
        pg.wait_for_function("window.__film && window.__film.ready", timeout=180000)
        info = pg.evaluate("({from: __film.from, duration: __film.duration, blur: __film.blur})")
        # 帧号优先：分段渲染必须逐帧对齐，不能靠秒数四舍五入
        if "--from-frame" in sys.argv:
            n0 = int(arg("--from-frame", 0)); t0 = n0 / FPS
        else:
            t0 = float(arg("--from", info["from"])); n0 = round(t0 * FPS)
        if "--to-frame" in sys.argv:
            n1 = int(arg("--to-frame", 0)); t1 = n1 / FPS
        else:
            t1 = float(arg("--to", info["duration"])); n1 = round(t1 * FPS)
        if n1 <= n0:
            b.close()
            sys.exit(f"渲染范围为空：帧 {n0}..{n1}")
        enc = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                                "-s", "1920x1080", "-r", str(FPS), "-i", "-",
                                "-c:v", "libx264", "-preset", preset, "-crf", crf,
                                "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(out)], stdin=subprocess.PIPE)
        st = time.time()

        def shot(t):
            # seek 和 __vk.wait() 合成一次 evaluate：少一次 CDP 往返（配图/视频帧解码完再截图）
            pg.evaluate("(t) => { window.__film.seek(t); return window.__vk ? window.__vk.wait() : null; }", t)
            return np.asarray(Image.open(io.BytesIO(pg.screenshot(type="jpeg", quality=95))).convert("RGB"))

        for i in range(n0, n1):
            t = i / FPS
            if any(a <= t < z for a, z in info["blur"]):
                k = 4
                acc = np.zeros((1080, 1920, 3), np.float32)
                for j in range(k):
                    acc += shot(t + ((j + 0.5) / k - 0.5) * 0.5 / FPS).astype(np.float32)
                frame = (acc / k + 0.5).astype(np.uint8)
            else:
                frame = shot(t)
            enc.stdin.write(frame.tobytes())
            if (i - n0) % 600 == 0:
                el, done = time.time() - st, i - n0 + 1
                print(f"  {t:7.2f}s  {done}/{n1 - n0}  {el:5.0f}s  ≈剩 {el / done * (n1 - n0 - done):5.0f}s", flush=True)
        b.close()
    enc.stdin.close(); enc.wait()
    if errs:
        print("页面报错：", errs[:5])
    print(f"→ {out}  ({time.time() - st:.0f}s)")


if __name__ == "__main__":
    main()
