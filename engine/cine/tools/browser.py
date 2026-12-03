"""cine 工具共用：找无头浏览器（跨平台）。

CINE_CHROME 环境变量优先；否则自动找 Playwright 缓存里最新的 chromium；
都没有就交给 Playwright 默认浏览器。CINE_GPU_ARGS 可覆盖 GPU 参数。
"""
import glob
import os
import sys
from pathlib import Path


def _gpu_args():
    if os.environ.get("CINE_GPU_ARGS"):
        return os.environ["CINE_GPU_ARGS"].split()
    if sys.platform == "darwin":
        return ["--use-angle=metal", "--enable-gpu", "--ignore-gpu-blocklist"]
    # Windows / Linux：无头环境用软件渲染最稳；有独显可设 CINE_GPU_ARGS="--use-angle=d3d11 --enable-gpu"
    return ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"]


GPU = _gpu_args()


def chrome():
    if os.environ.get("CINE_CHROME"):
        return os.environ["CINE_CHROME"]
    home = Path.home()
    patterns = []
    if sys.platform.startswith("win"):
        local = Path(os.environ.get("LOCALAPPDATA", home / "AppData/Local"))
        patterns = [
            local / "ms-playwright/chromium_headless_shell-*/chrome-headless-shell-win64/chrome-headless-shell.exe",
            local / "ms-playwright/chromium_headless_shell-*/chrome-headless-shell-win32/chrome-headless-shell.exe",
            local / "ms-playwright/chromium-*/chrome-win/chrome.exe",
        ]
    elif sys.platform == "darwin":
        patterns = [home / "Library/Caches/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-mac-*/chrome-headless-shell"]
    else:
        patterns = [home / ".cache/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-linux*/chrome-headless-shell"]
    found = []
    for pat in patterns:
        found.extend(Path(p) for p in glob.glob(str(pat)))
    found.sort(key=lambda p: p.stat().st_mtime if p.exists() else 0, reverse=True)
    return str(found[0]) if found else None


def launch(p):
    exe = chrome()
    return p.chromium.launch(executable_path=exe, args=GPU) if exe else p.chromium.launch(args=GPU)
