#!/usr/bin/env python3
"""分段增量渲染：把整片切成固定小段逐段渲染并缓存，改哪段只重渲哪段，最后 concat 拼回 picture.mp4。

为什么快：cine 的 seek(t) 是纯函数（同一 t 渲两次 0 像素差），所以任意帧区间都能单独渲染、单独缓存。
    改一个镜头通常只脏 1–2 段（默认 8 秒/段），不用整片重跑。

用法：
  python cine/tools/segment.py <课号> [--port 8964] [--seg 8] [--jobs 1] [--probe 1.0]
      [--only B05,B07] [--frames A:B] [--force] [--no-probe] [--dry-run]
      [--crf 12] [--preset veryfast] [--gpu auto|default|d3d11|swiftshader]

  --only B05,B07     明确改了哪几拍：直接强制重渲覆盖的段，跳过其余段的探针（最快）
  --frames 96:144    只看某段效果：只处理覆盖 [96,144) 帧的段，输出 build/segments/test_picture.mp4
  --force            无视缓存全部重渲（换引擎/大改后）
  --no-probe         不抽帧校验，只按段文件和 manifest 判断（快，但可能漏掉改动）
  --jobs 2           并行渲多段（核显/软件渲染下不建议 >1：会互相抢 GPU，反而更慢）
  --gpu auto         默认：Windows 先试 D3D11（核显约快 2 倍），失败自动切软件渲染重跑

缓存：build/segments/seg_<起帧>-<止帧>.mp4 + manifest.json（探针缩略图、引擎参数指纹）。
拼接：全部段就绪后 ffmpeg concat（copy，不重编码）→ picture.mp4，并校验总帧数；不符自动重编码回退。
断点续渲：每段渲染完立即写 manifest，中断后重跑只补没完成的段。
"""
import base64
import hashlib
import io
import json
import os
import socket
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

import numpy as np
from PIL import Image
from playwright.sync_api import sync_playwright

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent                 # 系列目录（cine/ 和 lessons/ 的上一级）
CINE = ROOT / "cine"
FPS = 60
SEG_VERSION = 1                            # segment.py 逻辑变化时 +1，让旧段缓存失效
THUMB = (96, 54)                           # 探针缩略图尺寸（够敏感、又抗 JPEG/GPU 微差）
PROBE_MAD = 2.0                            # 探针平均绝对差 ≤ 2 灰阶算同一帧


class RenderFail(RuntimeError):
    """段渲染/拼接失败（可切换 GPU 重试）。"""


def arg(name, default):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else default


def log(msg=""):
    print(msg, flush=True)


def gpu_args(mode):
    if mode == "d3d11":
        return ["--use-angle=d3d11", "--enable-gpu", "--ignore-gpu-blocklist"]
    if mode == "swiftshader":
        return ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"]
    return None


def launch(p, gpu):
    import browser as B
    exe = B.chrome()
    args = gpu_args(gpu) or B.GPU
    return p.chromium.launch(executable_path=exe, args=args) if exe else p.chromium.launch(args=args)


def http_ok(port):
    import urllib.request
    try:
        with urllib.request.urlopen(f"http://127.0.0.1:{int(port)}/cine/index.html", timeout=1.5) as r:
            return 200 <= r.status < 400
    except Exception:
        return False


def ensure_server(port):
    # TIME_WAIT 的端口 TCP connect 会成功但 HTTP 请求被拒，所以用 HTTP 探测，不用 socket connect
    if http_ok(port):
        return None
    log(f"  起静态服务器：http://127.0.0.1:{port}")
    p = subprocess.Popen([sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"],
                         cwd=str(ROOT), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(60):
        time.sleep(0.2)
        if http_ok(port):
            return p
    p.terminate()
    sys.exit(f"静态服务器起不来（端口 {port}）")


# ── 规划 ────────────────────────────────────────────────────────────────────

def plan(info, seg_sec):
    f0, fe = round(float(info["from"]) * FPS), round(float(info["duration"]) * FPS)
    step = max(1, round(seg_sec * FPS))
    segs, a = [], f0
    while a < fe:
        b = min(fe, a + step)
        segs.append({"f0": a, "f1": b, "id": f"{a:06d}-{b:06d}"})
        a = b
    return segs


def probe_frames(seg, probe_sec):
    step = max(6, round(probe_sec * FPS))
    fs = {seg["f0"] + step // 2, max(seg["f0"] + 1, seg["f1"] - 3)}
    f = seg["f0"] + step
    while f < seg["f1"] - 3:
        fs.add(f)
        f += step
    return sorted(x for x in fs if seg["f0"] <= x < seg["f1"])


def forced_segments(segs, times):
    out = set()
    for t in times:
        f = round(float(t) * FPS)
        for s in segs:
            if s["f0"] <= f < s["f1"]:
                out.add(s["id"])
    return out


# ── 缓存 / 校验 ─────────────────────────────────────────────────────────────

def engine_key(gpu, crf, preset, seg_sec):
    h = hashlib.sha1()
    files = [CINE / "engine" / n for n in ("core.js", "post.js", "glsl.js", "narr.js", "ui.js", "util.js", "know.js")]
    files += [CINE / "index.html", CINE / "tools" / "record.py"]
    for f in files:
        if f.exists():
            h.update(f.name.encode())
            h.update(f.read_bytes())
    h.update(f"v{SEG_VERSION}|{gpu}|{crf}|{preset}|{seg_sec}|1920x1080x{FPS}".encode())
    return h.hexdigest()


def load_manifest(path):
    if path.exists():
        try:
            return json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            pass
    return {"engine_key": "", "segments": {}}


def save_manifest(path, m):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(m, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, path)


def frame_count(p):
    r = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_packets",
                        "-show_entries", "stream=nb_read_packets", "-of", "csv=p=0", str(p)],
                       capture_output=True, text=True)
    try:
        return int(r.stdout.strip().splitlines()[0])
    except Exception:
        return -1


def seg_path(B, s):
    return B / "segments" / f"seg_{s['id']}.mp4"


def seg_ok(B, s):
    p = seg_path(B, s)
    if not p.exists() or p.stat().st_size < 4096:
        return False
    return frame_count(p) == s["f1"] - s["f0"]


def is_black(p, nframes):
    vals = []
    dur = nframes / FPS
    for frac in (0.1, 0.5, 0.9):
        r = subprocess.run(["ffmpeg", "-v", "error", "-ss", f"{dur * frac:.3f}", "-i", str(p),
                            "-frames:v", "1", "-vf", "scale=32:18,format=gray", "-f", "rawvideo", "-"],
                           capture_output=True)
        if r.stdout:
            vals.append(float(np.frombuffer(r.stdout, dtype=np.uint8).mean()))
    return bool(vals) and max(vals) < 8


def thumb(pg, t):
    pg.evaluate("(t) => { window.__film.seek(t); return window.__vk ? window.__vk.wait() : null; }", t)
    im = Image.open(io.BytesIO(pg.screenshot(type="jpeg", quality=95))).convert("L").resize(THUMB, Image.BILINEAR)
    return base64.b64encode(np.asarray(im, dtype=np.uint8).tobytes()).decode()


def same_probe(a_b64, b_b64):
    try:
        a = np.frombuffer(base64.b64decode(a_b64), dtype=np.uint8).astype(np.int16)
        b = np.frombuffer(base64.b64decode(b_b64), dtype=np.uint8).astype(np.int16)
        return float(np.mean(np.abs(a - b))) <= PROBE_MAD
    except Exception:
        return False


def read_info(lesson, port, gpu, only):
    with sync_playwright() as p:
        b = launch(p, gpu)
        pg = b.new_page(viewport={"width": 1920, "height": 1080})
        pg.goto(f"http://127.0.0.1:{port}/cine/index.html?lesson={lesson}&capture")
        pg.wait_for_function("window.__film && window.__film.ready", timeout=180000)
        info = pg.evaluate("({from: __film.from, duration: __film.duration, fps: __film.fps || 60, shots: __film.shots || [], blur: __film.blur || []})")
        if only:
            try:
                info["only_times"] = pg.evaluate("(list) => list.map((x) => __film.at(x))", only)
            except Exception as e:
                b.close()
                sys.exit(f"--only 里的拍号解析失败：{e}")
        b.close()
    return info


def probe_segments(lesson, port, gpu, segs, man, probe_sec, compare=True):
    """对 segs 抽探针帧。compare=True 时与 manifest 比对，返回 (变化的段, 新探针)。"""
    changed, fresh = set(), {}
    if not segs:
        return changed, fresh
    with sync_playwright() as p:
        b = launch(p, gpu)
        pg = b.new_page(viewport={"width": 1920, "height": 1080})
        pg.goto(f"http://127.0.0.1:{port}/cine/index.html?lesson={lesson}&capture")
        pg.wait_for_function("window.__film && window.__film.ready", timeout=180000)
        for s in segs:
            rec = man.get("segments", {}).get(s["id"], {})
            cached = {int(f): v for f, v in rec.get("probes", []) if isinstance(f, (int, float))}
            cur, ok = [], bool(cached) if compare else True
            for f in probe_frames(s, probe_sec):
                v = thumb(pg, f / FPS)
                cur.append([f, v])
                if compare:
                    if f in cached:
                        if not same_probe(cached[f], v):
                            ok = False
                    else:
                        ok = False
            fresh[s["id"]] = cur
            if compare and not ok:
                changed.add(s["id"])
        b.close()
    return changed, fresh


# ── 渲染 / 拼接 ─────────────────────────────────────────────────────────────

def render_seg(lesson, s, port, crf, preset, gpu, B, logdir):
    out_rel = f"segments/seg_{s['id']}.mp4"
    cmd = [sys.executable, str(CINE / "tools" / "record.py"), lesson,
           "--from-frame", str(s["f0"]), "--to-frame", str(s["f1"]),
           "--out", out_rel, "--crf", str(crf), "--preset", preset, "--port", str(port)]
    env = os.environ.copy()
    ga = gpu_args(gpu)
    if ga:
        env["CINE_GPU_ARGS"] = " ".join(ga)
    logp = logdir / f"seg_{s['id']}.log"
    with open(logp, "w", encoding="utf-8") as f:
        r = subprocess.run(cmd, cwd=str(ROOT), env=env, stdout=f, stderr=subprocess.STDOUT)
    if r.returncode != 0:
        raise RenderFail(f"段 {s['id']} 渲染失败（见 {logp}）")
    p = seg_path(B, s)
    n = frame_count(p)
    if n != s["f1"] - s["f0"]:
        raise RenderFail(f"段 {s['id']} 帧数不对：{n} != {s['f1'] - s['f0']}")
    if is_black(p, n):
        raise RenderFail(f"段 {s['id']} 全黑（GPU/浏览器可能出错）")


def render_many(lesson, todo, port, jobs, crf, preset, gpu, B, logdir):
    if not todo:
        return []
    log(f"  重渲 {len(todo)} 段，并行 {jobs}")
    fails = []
    with ThreadPoolExecutor(max_workers=max(1, jobs)) as ex:
        futs = {ex.submit(render_seg, lesson, s, port, crf, preset, gpu, B, logdir): s for s in todo}
        done = 0
        for fu in as_completed(futs):
            s = futs[fu]
            done += 1
            try:
                fu.result()
                log(f"  ✓ [{done}/{len(todo)}] {s['f0'] / FPS:6.1f}–{s['f1'] / FPS:6.1f}s")
            except Exception as e:
                fails.append(s["id"])
                log(f"  ✗ [{done}/{len(todo)}] {s['id']}：{e}")
    return fails


def concat(segs, B, out):
    segdir = B / "segments"
    lst = segdir / "concat.txt"
    lst.write_text("\n".join(f"file 'seg_{s['id']}.mp4'" for s in segs), encoding="utf-8")
    tmp = out.with_name(out.stem + ".tmp.mp4")
    total = sum(s["f1"] - s["f0"] for s in segs)
    r = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "concat", "-safe", "0",
                        "-i", str(lst), "-c", "copy", "-movflags", "+faststart", str(tmp)],
                       cwd=str(segdir), capture_output=True, text=True)
    if r.returncode == 0 and frame_count(tmp) == total:
        os.replace(tmp, out)
        return "copy"
    log(f"  concat copy 帧数不符（{frame_count(tmp) if tmp.exists() else '无输出'} != {total}），回退重编码")
    ins, fparts = [], []
    for i, s in enumerate(segs):
        ins += ["-i", str(segdir / f"seg_{s['id']}.mp4")]
        fparts.append(f"[{i}:v]")
    fc = "".join(fparts) + f"concat=n={len(segs)}:v=1:a=0[v]"
    r2 = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", *ins, "-filter_complex", fc, "-map", "[v]",
                         "-c:v", "libx264", "-preset", "veryfast", "-crf", "14", "-pix_fmt", "yuv420p",
                         "-movflags", "+faststart", str(tmp)], capture_output=True, text=True)
    if r2.returncode != 0 or frame_count(tmp) != total:
        raise RenderFail(f"拼接失败：{(r2.stderr or r.stderr)[-600:]}")
    os.replace(tmp, out)
    return "reencode"


# ── 主流程 ──────────────────────────────────────────────────────────────────

def run(lesson, gpu, port, seg_sec, jobs, probe_sec, crf, preset, only, frames, force, no_probe, dry):
    B = ROOT / "lessons" / lesson / "build"
    B.mkdir(parents=True, exist_ok=True)
    segdir = B / "segments"
    logdir = segdir / "logs"
    logdir.mkdir(parents=True, exist_ok=True)
    st = time.time()

    info = read_info(lesson, port, gpu, only)
    segs_all = plan(info, seg_sec)
    if not segs_all:
        sys.exit("没有可渲染的帧（duration 为 0？）")
    log(f"  成片 {float(info['duration']) - float(info['from']):.1f}s / {len(segs_all)} 段（每段 {seg_sec:g}s）")
    segs = segs_all
    if frames:
        a, b = (int(x) for x in frames.split(":"))
        segs = [s for s in segs_all if s["f1"] > a and s["f0"] < b]
        if not segs:
            sys.exit(f"--frames {frames} 没覆盖到任何段")

    mpath = segdir / "manifest.json"
    man = load_manifest(mpath)
    ek = engine_key(gpu, crf, preset, seg_sec)
    engine_changed = man.get("engine_key") != ek
    if engine_changed:
        log("  引擎或渲染参数变了 → 旧段缓存作废")
        man = {"engine_key": ek, "segments": {}}
    man["engine_key"] = ek

    dirty = {s["id"] for s in segs if not seg_ok(B, s)}
    fresh = {}
    if force:
        dirty = {s["id"] for s in segs}
        log("  --force：全部重渲")
    elif engine_changed:
        dirty = {s["id"] for s in segs}
        log("  引擎/参数变了 → 全部重渲")
    elif only:
        forced = forced_segments(segs, info.get("only_times", []))
        dirty |= forced
        log(f"  --only {','.join(only)} → 强制重渲 {len(forced)} 段（其余不探针）")
    elif not no_probe:
        rest = [s for s in segs if s["id"] not in dirty]
        if rest:
            log(f"  探针校验 {len(rest)} 段（每 {probe_sec:g}s 一帧）…")
            changed, fresh = probe_segments(lesson, port, gpu, rest, man, probe_sec)
            dirty |= changed
    else:
        log("  --no-probe：只按段文件和 manifest 判断")

    reuse = len(segs) - len(dirty)
    log(f"  段 {len(segs)} 个：复用 {reuse}，重渲 {len(dirty)}")
    if dry:
        for s in segs:
            log(f"    {'重渲' if s['id'] in dirty else '复用'}  {s['f0'] / FPS:6.1f}–{s['f1'] / FPS:6.1f}s  {s['id']}")
        return

    fails = render_many(lesson, [s for s in segs if s["id"] in dirty], port, jobs, crf, preset, gpu, B, logdir)
    if fails:
        raise RenderFail(f"{len(fails)} 段渲染失败：{', '.join(fails)}（修好重跑，已完成段会复用）")

    # 渲染后刷新脏段探针，保证下次直接命中
    need = [s for s in segs if s["id"] in dirty]
    if need:
        log(f"  刷新 {len(need)} 段探针…")
        _, fresh2 = probe_segments(lesson, port, gpu, need, man, probe_sec, compare=False)
        fresh.update(fresh2)

    for s in segs:
        rec = man.setdefault("segments", {}).setdefault(s["id"], {})
        rec["f0"], rec["f1"] = s["f0"], s["f1"]
        if s["id"] in fresh:
            rec["probes"] = fresh[s["id"]]
    save_manifest(mpath, man)

    out = (segdir / "test_picture.mp4") if frames else (B / "picture.mp4")
    mode = concat(segs, B, out)
    total = sum(s["f1"] - s["f0"] for s in segs)
    log(f"→ {out}  {total} 帧 / {total / FPS:.1f}s（{mode}）  用时 {time.time() - st:.0f}s")
    if frames:
        log("  （--frames 只拼了这一段，正式出片仍跑全片）")


def main():
    lesson = sys.argv[1]
    port = arg("--port", "8964")
    seg_sec = float(arg("--seg", "8"))
    jobs = max(1, int(arg("--jobs", "1")))
    probe_sec = float(arg("--probe", "1.0"))
    crf, preset = arg("--crf", "12"), arg("--preset", "veryfast")
    requested = arg("--gpu", "auto")
    only = [x.strip() for x in arg("--only", "").split(",") if x.strip()]
    frames = arg("--frames", "")
    force = "--force" in sys.argv
    no_probe = "--no-probe" in sys.argv
    dry = "--dry-run" in sys.argv

    if requested == "auto":
        gpu = "d3d11" if os.name == "nt" else "default"
    else:
        gpu = requested

    server = ensure_server(port)
    try:
        try:
            run(lesson, gpu, port, seg_sec, jobs, probe_sec, crf, preset, only, frames, force, no_probe, dry)
        except Exception as e:
            from playwright._impl._errors import Error as PWError
            if requested == "auto" and gpu != "swiftshader" and isinstance(e, (RenderFail, PWError)):
                log(f"  {gpu} 渲染失败：{e}")
                log("  → 切软件渲染（swiftshader）重跑，已完成段会保留")
                run(lesson, "swiftshader", port, seg_sec, jobs, probe_sec, crf, preset, only, frames, force, no_probe, dry)
            else:
                raise
    finally:
        if server and server.poll() is None:
            server.terminate()


if __name__ == "__main__":
    main()
