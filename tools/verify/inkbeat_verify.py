#!/usr/bin/env python3
from __future__ import annotations

import argparse
import array
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import wave
import zlib
from fractions import Fraction

TOOL_VERSION = "0.1.0"


class ToolError(Exception):
    pass


def find_tool(name: str, explicit: str | None) -> str:
    if explicit:
        if os.path.isfile(explicit):
            return explicit
        raise ToolError(f"{name} not found at {explicit}")
    env = os.environ.get("INKBEAT_" + name.upper())
    if env and os.path.isfile(env):
        return env
    found = shutil.which(name)
    if not found:
        raise ToolError(f"{name} not found on PATH (set INKBEAT_{name.upper()} or --{name})")
    return found


def run(args: list[str], *, binary: bool = False, check: bool = True, timeout: int = 900):
    proc = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    if check and proc.returncode != 0:
        err = proc.stderr.decode("utf-8", "replace")[-2000:]
        raise ToolError(f"command failed ({proc.returncode}): {os.path.basename(args[0])}: {err}")
    if binary:
        return proc
    return proc.stdout.decode("utf-8", "replace"), proc.stderr.decode("utf-8", "replace"), proc.returncode


def parse_rate(text: str) -> Fraction | None:
    if not text or text in ("0/0", "N/A"):
        return None
    if "/" in text:
        n, d = text.split("/", 1)
        if int(d) == 0:
            return None
        return Fraction(int(n), int(d))
    return Fraction(text)


def write_wav(path: str, samples_per_channel: list[array.array], rate: int) -> None:
    channels = len(samples_per_channel)
    n = len(samples_per_channel[0])
    out = array.array("h", bytes(2 * n * channels))
    for c, data in enumerate(samples_per_channel):
        for i in range(n):
            v = data[i]
            if v > 1.0:
                v = 1.0
            elif v < -1.0:
                v = -1.0
            out[i * channels + c] = int(round(v * 32767))
    if sys.byteorder == "big":
        out.byteswap()
    with wave.open(path, "wb") as w:
        w.setnchannels(channels)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(out.tobytes())


def click_track(rate: int, duration_s: float, first_s: float, interval_s: float,
                click_ms: float = 15.0, freq: float = 1000.0, amp: float = 0.8) -> tuple[array.array, list[float]]:
    n = int(round(duration_s * rate))
    data = array.array("d", bytes(8 * n))
    click_len = int(round(click_ms / 1000.0 * rate))
    times = []
    k = 0
    while True:
        t = first_s + k * interval_s
        start = int(round(t * rate))
        if start + click_len > n:
            break
        times.append(start / rate)
        for i in range(click_len):
            env = math.sin(math.pi * i / click_len) ** 0.25
            data[start + i] = amp * env * math.sin(2 * math.pi * freq * i / rate)
        k += 1
    return data, times


def write_png(path: str, width: int, height: int, pixel) -> None:
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        for x in range(width):
            raw.extend(pixel(x, y))

    def chunk(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def cover_pixel_factory(width: int, height: int):
    def px(x, y):
        g = 16 + int(40 * y / max(1, height - 1))
        r, gg, b = g, g + 2, g + 6
        if x % (width // 12 or 1) == 0 or y % (height // 12 or 1) == 0:
            r, gg, b = 60, 66, 80
        if abs(x - width // 2) < 3 or abs(y - height // 2) < 3:
            r, gg, b = 154, 184, 255
        if (x < width // 10 and y < width // 10) or (x > width - width // 10 and y > height - width // 10):
            r, gg, b = 242, 244, 247
        return (r, gg, b)
    return px


def cmd_fixtures(a) -> int:
    out = os.path.abspath(a.out)
    os.makedirs(out, exist_ok=True)
    made = {}

    for rate, ch, dur in ((48000, 2, 30.0), (44100, 1, 30.0), (48000, 2, 15.0), (48000, 2, 60.0)):
        data, times = click_track(rate, dur, 1.0, 1.0)
        name = f"sync_click_{rate // 1000 if rate % 1000 == 0 else rate / 1000:g}k_{'stereo' if ch == 2 else 'mono'}_{int(dur)}s.wav"
        write_wav(os.path.join(out, name), [data] * ch, rate)
        made[name] = {"rate": rate, "channels": ch, "duration_s": dur, "click_times_s": times}

    rate = 48000
    n = rate * 10
    tone = array.array("d", bytes(8 * n))
    for i in range(n):
        t = i / rate
        if t < 4.0 or t >= 6.0:
            tone[i] = 0.3 * math.sin(2 * math.pi * 220 * t)
    write_wav(os.path.join(out, "tone_220hz_gap_10s.wav"), [tone, tone], rate)
    made["tone_220hz_gap_10s.wav"] = {"rate": rate, "channels": 2, "duration_s": 10.0}

    data, times = click_track(48000, 10.0, 1.0, 1.0)
    uname = "Ніч у місті — тест 01.wav"
    write_wav(os.path.join(out, uname), [data, data], 48000)
    made[uname] = {"rate": 48000, "channels": 2, "duration_s": 10.0, "click_times_s": times}

    for w, h in ((1080, 1920), (1000, 1000), (640, 360)):
        name = f"cover_{w}x{h}.png"
        write_png(os.path.join(out, name), w, h, cover_pixel_factory(w, h))
        made[name] = {"width": w, "height": h}

    with open(os.path.join(out, "corrupt_empty.png"), "wb"):
        pass
    with open(os.path.join(out, "corrupt_text_as.png"), "wb") as f:
        f.write(b"this is not an image\n")
    with open(os.path.join(out, "sync_click_48k_stereo_30s.wav"), "rb") as f:
        head = f.read(44 + 1000)
    with open(os.path.join(out, "corrupt_truncated.wav"), "wb") as f:
        f.write(head)
    with open(os.path.join(out, "corrupt_random.mp3"), "wb") as f:
        f.write(bytes((i * 7919 + 13) % 256 for i in range(4096)))
    made.update({k: {"invalid": True} for k in (
        "corrupt_empty.png", "corrupt_text_as.png", "corrupt_truncated.wav", "corrupt_random.mp3")})

    ffmpeg = None
    try:
        ffmpeg = find_tool("ffmpeg", a.ffmpeg)
    except ToolError as e:
        print(f"note: {e}; skipping MP3/M4A/JPEG fixtures", file=sys.stderr)
    if ffmpeg:
        src = os.path.join(out, "sync_click_48k_stereo_30s.wav")
        variants = [
            ("sync_click_48k_stereo_30s.m4a", ["-c:a", "aac", "-b:a", "192k"]),
            ("sync_click_44.1k_stereo_30s.mp3", ["-ar", "44100", "-c:a", "libmp3lame", "-b:a", "192k"]),
        ]
        for name, codec in variants:
            dst = os.path.join(out, name)
            _, err, rc = run([ffmpeg, "-y", "-v", "error", "-i", src] + codec + [dst], check=False)
            if rc == 0:
                made[name] = {"derived_from": os.path.basename(src)}
            else:
                print(f"note: could not create {name}: {err.strip()[:200]}", file=sys.stderr)
        jpg = os.path.join(out, "cover_1080x1920.jpg")
        _, err, rc = run([ffmpeg, "-y", "-v", "error", "-i", os.path.join(out, "cover_1080x1920.png"),
                          "-q:v", "3", jpg], check=False)
        if rc == 0:
            made["cover_1080x1920.jpg"] = {"width": 1080, "height": 1920}

    manifest = {"tool": "inkbeat_verify", "version": TOOL_VERSION,
                "license": "original synthetic fixtures, no third-party content",
                "files": made}
    with open(os.path.join(out, "fixtures_manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print(f"wrote {len(made)} fixtures to {out}")
    return 0


def ffprobe_json(ffprobe: str, path: str, extra: list[str]) -> dict:
    out, _, _ = run([ffprobe, "-v", "error", "-print_format", "json"] + extra + [path])
    return json.loads(out or "{}")


def decode_gray_frame(ffmpeg: str, path: str, t: float, size=(32, 32)) -> bytes | None:
    proc = run([ffmpeg, "-v", "error", "-ss", f"{max(0.0, t):.6f}", "-i", path, "-frames:v", "1",
                "-vf", f"scale={size[0]}:{size[1]},format=gray", "-f", "rawvideo", "-"],
               binary=True, check=False)
    if proc.returncode != 0 or len(proc.stdout) < size[0] * size[1]:
        return None
    return proc.stdout[: size[0] * size[1]]


def decode_audio_mono(ffmpeg: str, path: str, rate: int) -> array.array:
    proc = run([ffmpeg, "-v", "error", "-i", path, "-map", "0:a:0", "-ac", "1", "-ar", str(rate),
                "-f", "s16le", "-acodec", "pcm_s16le", "-"], binary=True, check=False)
    if proc.returncode != 0:
        raise ToolError("audio decode failed: " + proc.stderr.decode("utf-8", "replace")[-500:])
    a = array.array("h")
    a.frombytes(proc.stdout[: len(proc.stdout) // 2 * 2])
    if sys.byteorder == "big":
        a.byteswap()
    return a


def probe_file(path: str, exp: dict, ffmpeg: str, ffprobe: str) -> dict:
    checks = []

    def check(name, ok, detail, severity="error"):
        checks.append({"check": name, "ok": bool(ok), "detail": detail, "severity": severity})
        return ok

    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        check("file_exists", False, "missing or empty file")
        return {"file": path, "pass": False, "checks": checks}

    try:
        info = ffprobe_json(ffprobe, path, ["-show_format", "-show_streams"])
    except ToolError as e:
        check("container_readable", False, str(e))
        return {"file": path, "pass": False, "checks": checks}

    fmt = info.get("format", {})
    streams = info.get("streams", [])
    check("container_mp4", "mp4" in fmt.get("format_name", ""), fmt.get("format_name"))
    vs = [s for s in streams if s.get("codec_type") == "video"]
    aus = [s for s in streams if s.get("codec_type") == "audio"]
    check("one_video_stream", len(vs) == 1, f"{len(vs)} video stream(s)")
    if exp.get("audio", True):
        check("one_audio_stream", len(aus) == 1, f"{len(aus)} audio stream(s)")
    if not vs:
        return {"file": path, "pass": False, "checks": checks, "format": fmt}

    v = vs[0]
    fps = Fraction(exp["fps"])
    frame_s = float(1 / fps)
    check("video_codec_h264", v.get("codec_name") == "h264", v.get("codec_name"))
    check("pixel_format_yuv420p", v.get("pix_fmt") in ("yuv420p", "yuvj420p"), v.get("pix_fmt"))
    check("dimensions", (v.get("width"), v.get("height")) == (exp["width"], exp["height"]),
          f"{v.get('width')}x{v.get('height')} expected {exp['width']}x{exp['height']}")
    rotation = None
    for sd in v.get("side_data_list", []) or []:
        if "rotation" in sd:
            rotation = sd["rotation"]
    check("no_rotation_metadata", rotation in (None, 0), f"rotation={rotation}")
    avg = parse_rate(v.get("avg_frame_rate", ""))
    rfr = parse_rate(v.get("r_frame_rate", ""))
    check("frame_rate", avg == fps and rfr == fps, f"avg={avg} r={rfr} expected {fps}")

    pk = ffprobe_json(ffprobe, path, ["-select_streams", "v:0", "-show_entries",
                                      "packet=pts_time,dts_time,flags", "-show_packets"]).get("packets", [])
    pts = sorted(float(p["pts_time"]) for p in pk if p.get("pts_time") not in (None, "N/A"))
    dts = [float(p["dts_time"]) for p in pk if p.get("dts_time") not in (None, "N/A")]
    mono = all(b > a for a, b in zip(dts, dts[1:]))
    check("dts_monotonic", mono and len(dts) == len(pk), f"{len(pk)} packets")
    uniq = len(set(round(x, 6) for x in pts)) == len(pts)
    check("pts_unique", uniq, f"{len(pts)} pts")
    deltas = [b - a for a, b in zip(pts, pts[1:])]
    max_dev = max((abs(d - frame_s) for d in deltas), default=0.0)
    check("constant_frame_rate", max_dev < frame_s * 0.05, f"max interval deviation {max_dev * 1000:.3f} ms")
    check("first_frame_keyframe", bool(pk) and "K" in pk[0].get("flags", ""), pk[0].get("flags") if pk else None)
    v_start0 = float(v.get("start_time") or 0.0)
    check("video_starts_at_zero", abs(v_start0) < frame_s / 2, f"video start_time {v_start0:.4f}s", severity="warning")

    n_frames = len(pk)
    v_dur = n_frames * frame_s
    result = {"video_frames": n_frames, "video_duration_s": round(v_dur, 6)}
    if "duration_s" in exp:
        want = float(exp["duration_s"])
        check("video_duration", abs(v_dur - want) <= frame_s + 1e-6,
              f"{v_dur:.4f}s from {n_frames} frames, expected {want:.4f}s ±1 frame")

    if aus and exp.get("audio", True):
        au = aus[0]
        check("audio_codec_aac", au.get("codec_name") == "aac", au.get("codec_name"))
        if exp.get("audio_rate"):
            check("audio_sample_rate", int(au.get("sample_rate", 0)) == exp["audio_rate"],
                  f"{au.get('sample_rate')} expected {exp['audio_rate']}")
        if exp.get("audio_channels"):
            check("audio_channels", au.get("channels") == exp["audio_channels"],
                  f"{au.get('channels')} expected {exp['audio_channels']}")
        a_dur = float(au.get("duration") or 0.0)
        result["audio_duration_s"] = a_dur
        if "duration_s" in exp:
            tol = frame_s + 1024.0 / float(au.get("sample_rate") or 48000) + 0.001
            check("audio_duration", abs(a_dur - float(exp["duration_s"])) <= tol,
                  f"{a_dur:.4f}s expected {float(exp['duration_s']):.4f}s ±{tol * 1000:.1f} ms")
        a_start = float(au.get("start_time") or 0.0)
        v_start = float(v.get("start_time") or 0.0)
        check("stream_start_aligned", abs(a_start - v_start) <= frame_s,
              f"audio start {a_start:.4f}s video start {v_start:.4f}s")
        if not exp.get("allow_silent"):
            pcm = decode_audio_mono(ffmpeg, path, 8000)
            peak = max((abs(x) for x in pcm), default=0)
            rms = math.sqrt(sum(x * x for x in pcm) / len(pcm)) if pcm else 0.0
            result["audio_peak_dbfs"] = round(20 * math.log10(peak / 32768.0), 2) if peak else None
            result["audio_rms_dbfs"] = round(20 * math.log10(rms / 32768.0), 2) if rms else None
            check("audio_not_silent", peak > 32768 * 0.001, f"peak={peak}")
            check("audio_not_clipping", peak < 32767, f"peak={peak}", severity="warning")

    times = {"first": 0.0, "middle": v_dur / 2, "last": max(0.0, v_dur - frame_s)}
    lum = {}
    for name, t in times.items():
        g = decode_gray_frame(ffmpeg, path, t)
        ok = g is not None
        mean = (sum(g) / len(g)) if ok else None
        p90 = sorted(g)[int(len(g) * 0.9)] if ok else None
        lum[name] = round(mean, 2) if ok else None
        check(f"decode_{name}_frame", ok, f"t={t:.3f}s mean_luma={lum[name]}")
        if ok and not exp.get("allow_black"):
            check(f"{name}_frame_not_black", p90 > 24, f"mean_luma={mean:.2f} p90={p90}")
    result["luma"] = lum

    _, err, rc = run([ffmpeg, "-v", "error", "-xerror", "-i", path, "-f", "null", "-"], check=False)
    check("full_decode_clean", rc == 0 and not err.strip(), (err.strip()[:300] or "no decoder errors"))

    with open(path, "rb") as f:
        head = f.read(1 << 16)
    moov, mdat = head.find(b"moov"), head.find(b"mdat")
    check("faststart_moov_first", moov != -1 and (mdat == -1 or moov < mdat), f"moov@{moov} mdat@{mdat}",
          severity="warning")

    passed = all(c["ok"] for c in checks if c["severity"] == "error")
    result.update({"file": path, "pass": passed, "checks": checks,
                   "format": {"format_name": fmt.get("format_name"), "size_bytes": int(fmt.get("size", 0)),
                              "bit_rate": int(fmt.get("bit_rate", 0) or 0)}})
    return result


def print_checks(res: dict) -> None:
    for c in res.get("checks", []):
        mark = "PASS" if c["ok"] else ("WARN" if c["severity"] == "warning" else "FAIL")
        print(f"  [{mark}] {c['check']}: {c['detail']}")
    print("RESULT:", "PASS" if res.get("pass") else "FAIL")


def cmd_probe(a) -> int:
    ffmpeg = find_tool("ffmpeg", a.ffmpeg)
    ffprobe = find_tool("ffprobe", a.ffprobe)
    exp = {"width": a.width, "height": a.height, "fps": a.fps, "audio": not a.no_audio,
           "allow_black": a.allow_black, "allow_silent": a.allow_silent}
    if a.duration is not None:
        exp["duration_s"] = a.duration
    if a.audio_rate:
        exp["audio_rate"] = a.audio_rate
    if a.audio_channels:
        exp["audio_channels"] = a.audio_channels
    res = probe_file(a.file, exp, ffmpeg, ffprobe)
    res["expected"] = exp
    res["tool_version"] = TOOL_VERSION
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump(res, f, ensure_ascii=False, indent=2)
    print(f"probe {a.file}")
    print_checks(res)
    return 0 if res["pass"] else 1


def video_flash_onsets(ffmpeg: str, ffprobe: str, path: str) -> tuple[list[float], list[float]]:
    frames = ffprobe_json(ffprobe, path, ["-select_streams", "v:0", "-show_entries",
                                          "frame=best_effort_timestamp_time", "-show_frames"]).get("frames", [])
    ts = [float(f["best_effort_timestamp_time"]) for f in frames
          if f.get("best_effort_timestamp_time") not in (None, "N/A")]
    proc = run([ffmpeg, "-v", "error", "-i", path, "-map", "0:v:0", "-vf", "scale=16:16,format=gray",
                "-fps_mode", "passthrough", "-f", "rawvideo", "-"], binary=True)
    raw = proc.stdout
    n = len(raw) // 256
    means = [sum(raw[i * 256:(i + 1) * 256]) / 256.0 for i in range(n)]
    if len(ts) != n:
        raise ToolError(f"frame count mismatch: {len(ts)} timestamps vs {n} decoded frames")
    if not means:
        return [], []
    lo, hi = min(means), max(means)
    if hi - lo < 40:
        return [], means
    thr = (lo + hi) / 2
    onsets = [ts[i] for i in range(1, n) if means[i] >= thr > means[i - 1]]
    if means[0] >= thr:
        onsets.insert(0, ts[0])
    return onsets, means


def audio_click_onsets(ffmpeg: str, ffprobe: str, path: str, rate: int = 48000,
                       min_gap_s: float = 0.25) -> list[float]:
    info = ffprobe_json(ffprobe, path, ["-select_streams", "a:0", "-show_streams"]).get("streams", [])
    if not info:
        return []
    start = float(info[0].get("start_time") or 0.0)
    pcm = decode_audio_mono(ffmpeg, path, rate)
    peak = max((abs(x) for x in pcm), default=0)
    if peak < 300:
        return []
    thr = peak * 0.3
    gap = int(min_gap_s * rate)
    onsets = []
    last = -gap
    for i, x in enumerate(pcm):
        if (x > thr or -x > thr) and i - last >= gap:
            onsets.append(start + i / rate)
            last = i
        elif x > thr or -x > thr:
            last = i
    return onsets


def cmd_sync(a) -> int:
    ffmpeg = find_tool("ffmpeg", a.ffmpeg)
    ffprobe = find_tool("ffprobe", a.ffprobe)
    flashes, _ = video_flash_onsets(ffmpeg, ffprobe, a.file)
    clicks = audio_click_onsets(ffmpeg, ffprobe, a.file)
    pairs = []
    used = set()
    for f in flashes:
        best = None
        for j, c in enumerate(clicks):
            if j in used:
                continue
            d = c - f
            if abs(d) <= 0.5 and (best is None or abs(d) < abs(best[1])):
                best = (j, d)
        if best is not None:
            used.add(best[0])
            pairs.append({"flash_s": round(f, 6), "click_s": round(clicks[best[0]], 6),
                          "offset_ms": round(best[1] * 1000, 3)})
    offs = [p["offset_ms"] for p in pairs]
    max_abs = max((abs(o) for o in offs), default=None)
    mean = (sum(offs) / len(offs)) if offs else None
    problems = []
    if len(pairs) < a.min_events:
        problems.append(f"only {len(pairs)} matched flash/click pairs (need ≥{a.min_events})")
    if len(flashes) != len(clicks):
        problems.append(f"{len(flashes)} flashes vs {len(clicks)} clicks")
    if max_abs is not None and max_abs > a.tolerance_ms:
        problems.append(f"max |offset| {max_abs:.1f} ms > {a.tolerance_ms} ms")
    res = {"file": a.file, "tool_version": TOOL_VERSION, "flashes": len(flashes), "clicks": len(clicks),
           "pairs": pairs, "mean_offset_ms": None if mean is None else round(mean, 3),
           "max_abs_offset_ms": max_abs, "tolerance_ms": a.tolerance_ms,
           "convention": "offset = audio click time - video flash time (positive: audio late)",
           "pass": not problems, "problems": problems}
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump(res, f, ensure_ascii=False, indent=2)
    print(f"sync {a.file}: {len(flashes)} flashes, {len(clicks)} clicks, {len(pairs)} pairs")
    if offs:
        print(f"  mean offset {mean:+.2f} ms, max |offset| {max_abs:.2f} ms (tolerance {a.tolerance_ms} ms)")
    for p in problems:
        print("  FAIL:", p)
    print("RESULT:", "PASS" if res["pass"] else "FAIL")
    return 0 if res["pass"] else 1


LICENSE_PATTERNS = [
    ("AGPL-3.0", [r"GNU AFFERO GENERAL PUBLIC LICENSE"]),
    ("LGPL", [r"GNU (LESSER|LIBRARY) GENERAL PUBLIC LICENSE"]),
    ("GPL", [r"GNU GENERAL PUBLIC LICENSE"]),
    ("SSPL-1.0", [r"Server Side Public License"]),
    ("MPL-2.0", [r"Mozilla Public License,? (Version|v\.?) ?2\.0"]),
    ("Apache-2.0", [r"Apache License[,\s]+Version 2\.0"]),
    ("BSD-3-Clause", [r"Redistribution and use in source and binary forms",
                      r"(Neither the name|names of its\s+contributors)"]),
    ("BSD-2-Clause", [r"Redistribution and use in source and binary forms"]),
    ("MIT", [r"Permission is hereby granted, free of charge, to any person obtaining"]),
    ("ISC", [r"Permission to use, copy, modify, and(/or)? distribute this software for any"]),
    ("Zlib", [r"This software is provided 'as-is', without any express or implied",
              r"altered source versions must be plainly marked"]),
    ("Unlicense", [r"This is free and unencumbered software released into the public domain"]),
    ("OFL-1.1", [r"SIL OPEN FONT LICENSE"]),
]

LICENSE_FILE_RE = re.compile(r"^(LICEN[CS]E|COPYING|UNLICENSE)(\.(md|txt))?$", re.IGNORECASE)
SDK_PACKAGES = {"flutter", "flutter_test", "flutter_driver", "flutter_localizations",
                "flutter_web_plugins", "integration_test", "sky_engine", "fuchsia_remote_debug_protocol"}


def classify_license(text: str) -> str:
    head = text[:20000]
    for spdx, pats in LICENSE_PATTERNS:
        if all(re.search(p, head, re.IGNORECASE) for p in pats):
            return spdx
    return "UNKNOWN"


def load_policy(path: str | None) -> dict:
    default = {
        "allow": ["MIT", "BSD-2-Clause", "BSD-3-Clause", "Apache-2.0", "ISC", "Zlib", "Unlicense", "OFL-1.1"],
        "review": ["MPL-2.0", "LGPL"],
        "deny": ["GPL", "AGPL-3.0", "SSPL-1.0", "UNKNOWN", "MISSING"],
        "exceptions": {},
    }
    if path:
        with open(path, encoding="utf-8") as f:
            default.update(json.load(f))
    return default


def resolve_root(config_dir: str, root_uri: str) -> str:
    if root_uri.startswith("file://"):
        p = root_uri[len("file://"):]
        if re.match(r"^/[A-Za-z]:/", p):
            p = p[1:]
        from urllib.parse import unquote
        return os.path.normpath(unquote(p))
    from urllib.parse import unquote
    return os.path.normpath(os.path.join(config_dir, unquote(root_uri)))


def path_within(child: str, parent: str) -> bool:
    try:
        common = os.path.commonpath([os.path.abspath(child), os.path.abspath(parent)])
    except ValueError:
        return False
    return os.path.normcase(common) == os.path.normcase(os.path.abspath(parent))


def cmd_licenses(a) -> int:
    app = os.path.abspath(a.app)
    cfg_path = os.path.join(app, ".dart_tool", "package_config.json")
    if not os.path.isfile(cfg_path):
        raise ToolError(f"{cfg_path} not found — run 'flutter pub get' first")
    with open(cfg_path, encoding="utf-8") as f:
        cfg = json.load(f)
    policy = load_policy(a.policy)
    repo = app
    while True:
        if os.path.exists(os.path.join(repo, ".git")):
            break
        parent = os.path.dirname(repo)
        if parent == repo:
            repo = None
            break
        repo = parent
    rows = []
    for pkg in cfg.get("packages", []):
        name = pkg["name"]
        root = resolve_root(os.path.dirname(cfg_path), pkg["rootUri"])
        if os.path.normcase(root) == os.path.normcase(app):
            continue
        if repo and path_within(root, repo):
            rows.append({"package": name, "license": "FIRST-PARTY", "decision": "allow",
                         "source": os.path.relpath(root, repo).replace(os.sep, "/")})
            continue
        files = []
        lic_dir = root
        if os.path.isdir(root):
            files = sorted(fn for fn in os.listdir(root) if LICENSE_FILE_RE.match(fn))
        if not files and name in SDK_PACKAGES:
            up = root
            for _ in range(3):
                up = os.path.dirname(up)
                if os.path.isdir(up):
                    found = sorted(fn for fn in os.listdir(up) if LICENSE_FILE_RE.match(fn))
                    if found:
                        files, lic_dir = found, up
                        break
        if not files:
            spdx = "MISSING"
            note = "no LICENSE file in package root"
        else:
            with open(os.path.join(lic_dir, files[0]), encoding="utf-8", errors="replace") as f:
                text = f.read()
            spdx = classify_license(text)
            note = os.path.relpath(os.path.join(lic_dir, files[0]), root).replace(os.sep, "/")
            if name in SDK_PACKAGES:
                note += " (Flutter SDK; full notices via LicenseRegistry/showLicensePage)"
                if name == "sky_engine" and spdx != "BSD-3-Clause":
                    spdx = "BSD-3-Clause"
                    note += "; aggregated engine notices — review in release audit"
        if name in policy.get("exceptions", {}):
            decision = "allow"
            note += f"; exception: {policy['exceptions'][name]}"
        elif spdx in policy["deny"]:
            decision = "deny"
        elif spdx in policy["review"]:
            decision = "review"
        elif spdx in policy["allow"]:
            decision = "allow"
        else:
            decision = "deny"
        rows.append({"package": name, "license": spdx, "decision": decision, "source": note})
    rows.sort(key=lambda r: r["package"])
    denied = [r for r in rows if r["decision"] == "deny"]
    review = [r for r in rows if r["decision"] == "review"]
    report = {"tool_version": TOOL_VERSION, "app": app, "packages": rows,
              "denied": len(denied), "review": len(review), "pass": not denied}
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump(report, f, ensure_ascii=False, indent=2)
    if a.markdown:
        with open(a.markdown, "w", encoding="utf-8") as f:
            f.write("# Dart package license audit\n\nGenerated by tools/verify/inkbeat_verify.py licenses. "
                    "Heuristic classification — not legal advice.\n\n")
            f.write("| Package | License | Decision | Source |\n|---|---|---|---|\n")
            for r in rows:
                f.write(f"| {r['package']} | {r['license']} | {r['decision']} | {r['source']} |\n")
    for r in rows:
        print(f"  {r['decision']:6} {r['license']:13} {r['package']}")
    print(f"{len(rows)} packages, {len(denied)} denied, {len(review)} need review")
    print("RESULT:", "PASS" if report["pass"] else "FAIL")
    return 0 if report["pass"] else 1


def _rel_lum(hex_color: str) -> float:
    h = hex_color.lstrip("#")
    if not re.fullmatch(r"[0-9A-Fa-f]{6}", h):
        raise ToolError(f"bad colour {hex_color!r}")
    def ch(c):
        c = int(c, 16) / 255.0
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = ch(h[0:2]), ch(h[2:4]), ch(h[4:6])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast_ratio(a: str, b: str) -> float:
    la, lb = sorted((_rel_lum(a), _rel_lum(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def cmd_tokens(a) -> int:
    with open(a.file, encoding="utf-8") as f:
        tokens = json.load(f)
    rows, failed = [], 0
    for theme in ("dark", "light"):
        t = tokens.get(theme)
        if not isinstance(t, dict):
            raise ToolError(f"theme {theme!r} missing")
        pairs = [(fg, bg) for fg in ("text", "muted", "accent", "danger", "success")
                 for bg in ("background", "panel", "raised")]
        pairs.append(("onAccent", "accent"))
        for fg, bg in pairs:
            if fg not in t or bg not in t:
                rows.append((theme, fg, bg, None, "MISSING"))
                failed += 1
                continue
            c = contrast_ratio(t[fg], t[bg])
            ok = c >= a.min_ratio
            failed += 0 if ok else 1
            rows.append((theme, fg, bg, c, "PASS" if ok else "FAIL"))
    for theme, fg, bg, c, st in rows:
        print(f"  [{st}] {theme:5} {fg:8} on {bg:10} {'' if c is None else f'{c:5.2f}:1'}")
    print("RESULT:", "PASS" if not failed else f"FAIL ({failed})")
    return 0 if not failed else 1


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="inkbeat_verify", description="InkBeat media verification tools")
    p.add_argument("--version", action="version", version=TOOL_VERSION)
    sub = p.add_subparsers(dest="cmd", required=True)

    f = sub.add_parser("fixtures", help="generate synthetic fixtures")
    f.add_argument("--out", required=True)
    f.add_argument("--ffmpeg")
    f.set_defaults(fn=cmd_fixtures)

    pr = sub.add_parser("probe", help="verify an exported MP4")
    pr.add_argument("file")
    pr.add_argument("--width", type=int, default=1080)
    pr.add_argument("--height", type=int, default=1920)
    pr.add_argument("--fps", default="30/1")
    pr.add_argument("--duration", type=float, help="expected duration in seconds")
    pr.add_argument("--audio-rate", type=int, default=48000)
    pr.add_argument("--audio-channels", type=int, default=2)
    pr.add_argument("--no-audio", action="store_true")
    pr.add_argument("--allow-black", action="store_true")
    pr.add_argument("--allow-silent", action="store_true")
    pr.add_argument("--json")
    pr.add_argument("--ffmpeg")
    pr.add_argument("--ffprobe")
    pr.set_defaults(fn=cmd_probe)

    s = sub.add_parser("sync", help="measure A/V sync of a flash/click export")
    s.add_argument("file")
    s.add_argument("--tolerance-ms", type=float, default=40.0)
    s.add_argument("--min-events", type=int, default=5)
    s.add_argument("--json")
    s.add_argument("--ffmpeg")
    s.add_argument("--ffprobe")
    s.set_defaults(fn=cmd_sync)

    li = sub.add_parser("licenses", help="audit Dart package licenses")
    li.add_argument("--app", required=True, help="Flutter/Dart package dir containing .dart_tool/")
    li.add_argument("--policy")
    li.add_argument("--json")
    li.add_argument("--markdown")
    li.set_defaults(fn=cmd_licenses)

    tk = sub.add_parser("tokens", help="check WCAG contrast of design tokens")
    tk.add_argument("file")
    tk.add_argument("--min-ratio", type=float, default=4.5)
    tk.set_defaults(fn=cmd_tokens)

    a = p.parse_args(argv)
    try:
        return a.fn(a)
    except ToolError as e:
        print("ERROR:", e, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
