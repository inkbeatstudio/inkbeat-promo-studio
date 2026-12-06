import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("inkbeat_verify", os.path.join(HERE, "inkbeat_verify.py"))
iv = importlib.util.module_from_spec(spec)
spec.loader.exec_module(iv)

FFMPEG = shutil.which("ffmpeg")
FFPROBE = shutil.which("ffprobe")
HAVE_FF = bool(FFMPEG and FFPROBE)


def ff(*args):
    subprocess.run([FFMPEG, "-y", "-v", "error"] + list(args), check=True)


class Base(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.mkdtemp(prefix="inkbeat_verify_")
        cls.fx = os.path.join(cls.tmp, "fixtures")
        rc = iv.main(["fixtures", "--out", cls.fx])
        assert rc == 0

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def p(self, name):
        return os.path.join(self.tmp, name)


class FixtureTests(Base):
    def test_manifest_and_click_times(self):
        with open(os.path.join(self.fx, "fixtures_manifest.json"), encoding="utf-8") as f:
            m = json.load(f)
        entry = m["files"]["sync_click_48k_stereo_30s.wav"]
        self.assertEqual(len(entry["click_times_s"]), 29)
        self.assertAlmostEqual(entry["click_times_s"][0], 1.0)
        self.assertAlmostEqual(entry["click_times_s"][-1], 29.0)

    def test_wav_parameters(self):
        for name, rate, ch, dur in (("sync_click_48k_stereo_30s.wav", 48000, 2, 30),
                                    ("sync_click_44.1k_mono_30s.wav", 44100, 1, 30),
                                    ("Ніч у місті — тест 01.wav", 48000, 2, 10)):
            with wave.open(os.path.join(self.fx, name), "rb") as w:
                self.assertEqual(w.getframerate(), rate, name)
                self.assertEqual(w.getnchannels(), ch, name)
                self.assertEqual(w.getnframes(), rate * dur, name)

    def test_png_header(self):
        with open(os.path.join(self.fx, "cover_1080x1920.png"), "rb") as f:
            head = f.read(24)
        self.assertEqual(head[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(int.from_bytes(head[16:20], "big"), 1080)
        self.assertEqual(int.from_bytes(head[20:24], "big"), 1920)

    def test_corrupt_files_present(self):
        for n in ("corrupt_empty.png", "corrupt_text_as.png", "corrupt_truncated.wav", "corrupt_random.mp3"):
            self.assertTrue(os.path.exists(os.path.join(self.fx, n)), n)

    def test_classify_click_track_sample_exact(self):
        data, times = iv.click_track(48000, 5.0, 1.0, 1.0)
        self.assertEqual(times, [1.0, 2.0, 3.0, 4.0])
        self.assertEqual(data[47999], 0.0)


@unittest.skipUnless(HAVE_FF, "ffmpeg/ffprobe not available")
class ProbeTests(Base):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        cover = os.path.join(cls.fx, "cover_1080x1920.png")
        wav = os.path.join(cls.fx, "sync_click_48k_stereo_15s.wav")
        common_v = ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-r", "30"]
        common_a = ["-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2"]
        cls.good = os.path.join(cls.tmp, "good.mp4")
        ff("-loop", "1", "-framerate", "30", "-i", cover, "-i", wav, "-t", "10",
           *common_v, *common_a, "-movflags", "+faststart", cls.good)
        cls.small = os.path.join(cls.tmp, "small.mp4")
        ff("-loop", "1", "-framerate", "30", "-i", cover, "-i", wav, "-t", "10", "-vf", "scale=720:1280",
           *common_v, *common_a, cls.small)
        cls.black = os.path.join(cls.tmp, "black.mp4")
        ff("-f", "lavfi", "-i", "color=c=black:s=1080x1920:r=30", "-i", wav, "-t", "10",
           *common_v, *common_a, cls.black)
        cls.silent = os.path.join(cls.tmp, "noaudio.mp4")
        ff("-loop", "1", "-framerate", "30", "-i", cover, "-t", "10", *common_v, cls.silent)
        cls.trunc = os.path.join(cls.tmp, "truncated.mp4")
        with open(cls.good, "rb") as f:
            data = f.read()
        with open(cls.trunc, "wb") as f:
            f.write(data[: len(data) * 2 // 3])

    def probe(self, path, **kw):
        exp = {"width": 1080, "height": 1920, "fps": "30/1", "duration_s": 10.0,
               "audio_rate": 48000, "audio_channels": 2}
        exp.update(kw)
        return iv.probe_file(path, exp, FFMPEG, FFPROBE)

    def failed(self, res):
        return {c["check"] for c in res["checks"] if not c["ok"] and c["severity"] == "error"}

    def test_good_file_passes(self):
        res = self.probe(self.good)
        self.assertTrue(res["pass"], self.failed(res))
        self.assertEqual(res["video_frames"], 300)

    def test_wrong_duration_fails(self):
        res = self.probe(self.good, duration_s=10.2)
        self.assertIn("video_duration", self.failed(res))

    def test_wrong_size_fails(self):
        res = self.probe(self.small)
        self.assertIn("dimensions", self.failed(res))

    def test_black_frames_fail(self):
        res = self.probe(self.black)
        self.assertTrue({"first_frame_not_black", "middle_frame_not_black"} <= self.failed(res))
        self.assertTrue(self.probe(self.black, allow_black=True)["pass"])

    def test_missing_audio_fails(self):
        res = self.probe(self.silent)
        self.assertIn("one_audio_stream", self.failed(res))

    def test_truncated_fails(self):
        res = self.probe(self.trunc)
        self.assertFalse(res["pass"])

    def test_cli_exit_codes(self):
        self.assertEqual(iv.main(["probe", self.good, "--duration", "10"]), 0)
        self.assertEqual(iv.main(["probe", self.small, "--duration", "10"]), 1)
        self.assertEqual(iv.main(["probe", self.good, "--ffprobe", "/nonexistent/ffprobe"]), 2)


@unittest.skipUnless(HAVE_FF, "ffmpeg/ffprobe not available")
class SyncTests(Base):
    @classmethod
    def setUpClass(cls):
        super().setUpClass()
        wav = os.path.join(cls.fx, "sync_click_48k_stereo_15s.wav")
        flash = "drawbox=x=0:y=0:w=iw:h=ih:color=white:t=fill:enable='gte(t,1)*lt(mod(t,1),0.1)'"
        v = ["-c:v", "libx264", "-preset", "ultrafast", "-pix_fmt", "yuv420p", "-r", "30"]
        a = ["-c:a", "aac", "-b:a", "128k", "-ar", "48000"]
        src = ["-f", "lavfi", "-i", "color=c=black:s=360x640:r=30"]
        cls.synced = os.path.join(cls.tmp, "sync_ok.mp4")
        ff(*src, "-i", wav, "-t", "12", "-vf", flash, *v, *a, cls.synced)
        cls.late = os.path.join(cls.tmp, "sync_late120.mp4")
        ff(*src, "-i", wav, "-t", "12", "-vf", flash, "-af", "adelay=120|120", *v, *a, cls.late)
        cls.early = os.path.join(cls.tmp, "sync_early60.mp4")
        ff(*src, "-i", wav, "-t", "12", "-vf", flash, "-af", "atrim=start=0.06,asetpts=PTS-STARTPTS",
           *v, *a, cls.early)

    def test_synced_passes(self):
        out = self.p("sync_ok.json")
        self.assertEqual(iv.main(["sync", self.synced, "--json", out]), 0)
        with open(out, encoding="utf-8") as f:
            r = json.load(f)
        self.assertGreaterEqual(len(r["pairs"]), 10)
        self.assertLess(r["max_abs_offset_ms"], 5.0)

    def test_late_audio_detected(self):
        out = self.p("sync_late.json")
        self.assertEqual(iv.main(["sync", self.late, "--json", out]), 1)
        with open(out, encoding="utf-8") as f:
            r = json.load(f)
        self.assertAlmostEqual(r["mean_offset_ms"], 120.0, delta=5.0)

    def test_early_audio_detected_sign(self):
        out = self.p("sync_early.json")
        rc = iv.main(["sync", self.early, "--json", out, "--tolerance-ms", "40"])
        with open(out, encoding="utf-8") as f:
            r = json.load(f)
        self.assertAlmostEqual(r["mean_offset_ms"], -60.0, delta=5.0)
        self.assertEqual(rc, 1)


class LicenseTests(unittest.TestCase):
    MIT = ("Copyright (c) 2024 X\n\nPermission is hereby granted, free of charge, to any person obtaining a copy "
           "of this software...")
    BSD3 = ("Copyright 2014 The Flutter Authors.\n\nRedistribution and use in source and binary forms, with or "
            "without modification, are permitted...\n* Neither the name of Google Inc. nor the names of its\n"
            "contributors may be used to endorse...")
    GPL = "GNU GENERAL PUBLIC LICENSE\nVersion 3, 29 June 2007\n"
    APACHE = "Apache License\nVersion 2.0, January 2004\nhttp://www.apache.org/licenses/"

    def make_app(self, pkgs):
        root = tempfile.mkdtemp(prefix="inkbeat_lic_")
        self.addCleanup(shutil.rmtree, root, ignore_errors=True)
        app = os.path.join(root, "app")
        os.makedirs(os.path.join(app, ".dart_tool"))
        entries = [{"name": "app", "rootUri": "../", "packageUri": "lib/"}]
        for i, (name, text) in enumerate(pkgs):
            d = os.path.join(root, "cache", name + "-1.0.0")
            os.makedirs(d)
            if text is not None:
                with open(os.path.join(d, "LICENSE"), "w", encoding="utf-8") as f:
                    f.write(text)
            uri = ("file://" + d.replace(os.sep, "/")) if i % 2 == 0 else os.path.relpath(
                d, os.path.join(app, ".dart_tool")).replace(os.sep, "/")
            entries.append({"name": name, "rootUri": uri, "packageUri": "lib/"})
        with open(os.path.join(app, ".dart_tool", "package_config.json"), "w", encoding="utf-8") as f:
            json.dump({"configVersion": 2, "packages": entries}, f)
        return app

    def test_classifier(self):
        self.assertEqual(iv.classify_license(self.MIT), "MIT")
        self.assertEqual(iv.classify_license(self.BSD3), "BSD-3-Clause")
        self.assertEqual(iv.classify_license(self.GPL), "GPL")
        self.assertEqual(iv.classify_license(self.APACHE), "Apache-2.0")
        self.assertEqual(iv.classify_license("GNU LESSER GENERAL PUBLIC LICENSE"), "LGPL")
        self.assertEqual(iv.classify_license("all rights reserved"), "UNKNOWN")

    def test_allowed_set_passes(self):
        app = self.make_app([("a_mit", self.MIT), ("b_bsd", self.BSD3), ("c_apache", self.APACHE)])
        self.assertEqual(iv.main(["licenses", "--app", app]), 0)

    def test_gpl_and_missing_fail(self):
        app = self.make_app([("a_mit", self.MIT), ("bad_gpl", self.GPL), ("no_license", None)])
        out = os.path.join(app, "report.json")
        md = os.path.join(app, "report.md")
        self.assertEqual(iv.main(["licenses", "--app", app, "--json", out, "--markdown", md]), 1)
        with open(out, encoding="utf-8") as f:
            r = json.load(f)
        dec = {p["package"]: (p["license"], p["decision"]) for p in r["packages"]}
        self.assertEqual(dec["bad_gpl"], ("GPL", "deny"))
        self.assertEqual(dec["no_license"], ("MISSING", "deny"))
        self.assertEqual(dec["a_mit"], ("MIT", "allow"))
        self.assertNotIn("app", dec)
        self.assertTrue(os.path.getsize(md) > 0)

    def test_sdk_package_uses_sdk_root_license(self):
        root = tempfile.mkdtemp(prefix="inkbeat_sdk_")
        self.addCleanup(shutil.rmtree, root, ignore_errors=True)
        sdk = os.path.join(root, "flutter")
        os.makedirs(os.path.join(sdk, "packages", "flutter_test"))
        with open(os.path.join(sdk, "LICENSE"), "w", encoding="utf-8") as f:
            f.write(self.BSD3)
        app = os.path.join(root, "app")
        os.makedirs(os.path.join(app, ".dart_tool"))
        cfg = {"configVersion": 2, "packages": [
            {"name": "app", "rootUri": "../", "packageUri": "lib/"},
            {"name": "flutter_test", "rootUri": "file://" + os.path.join(sdk, "packages", "flutter_test").replace(os.sep, "/"),
             "packageUri": "lib/"},
            {"name": "random_pkg", "rootUri": "file://" + os.path.join(sdk, "packages", "flutter_test").replace(os.sep, "/"),
             "packageUri": "lib/"}]}
        with open(os.path.join(app, ".dart_tool", "package_config.json"), "w", encoding="utf-8") as f:
            json.dump(cfg, f)
        out = os.path.join(root, "r.json")
        self.assertEqual(iv.main(["licenses", "--app", app, "--json", out]), 1)
        with open(out, encoding="utf-8") as f:
            dec = {p["package"]: (p["license"], p["decision"]) for p in json.load(f)["packages"]}
        self.assertEqual(dec["flutter_test"], ("BSD-3-Clause", "allow"))
        self.assertEqual(dec["random_pkg"], ("MISSING", "deny"))

    def test_first_party_packages_inside_repo(self):
        root = tempfile.mkdtemp(prefix="inkbeat_repo_")
        self.addCleanup(shutil.rmtree, root, ignore_errors=True)
        os.makedirs(os.path.join(root, ".git"))
        app = os.path.join(root, "apps", "studio")
        core = os.path.join(root, "packages", "project_core")
        os.makedirs(os.path.join(app, ".dart_tool"))
        os.makedirs(core)
        cfg = {"configVersion": 2, "packages": [
            {"name": "inkbeat_studio", "rootUri": "../", "packageUri": "lib/"},
            {"name": "project_core", "rootUri": "../../../packages/project_core", "packageUri": "lib/"}]}
        with open(os.path.join(app, ".dart_tool", "package_config.json"), "w", encoding="utf-8") as f:
            json.dump(cfg, f)
        out = os.path.join(root, "r.json")
        self.assertEqual(iv.main(["licenses", "--app", app, "--json", out]), 0)
        with open(out, encoding="utf-8") as f:
            rows = json.load(f)["packages"]
        self.assertEqual(rows, [{"package": "project_core", "license": "FIRST-PARTY", "decision": "allow",
                                 "source": "packages/project_core"}])

    def test_path_within(self):
        self.assertTrue(iv.path_within("/a/b/c", "/a/b"))
        self.assertFalse(iv.path_within("/a/bc", "/a/b"))
        self.assertFalse(iv.path_within("/x/y", "/a/b"))
        orig = iv.os.path.commonpath
        def raising(paths):
            raise ValueError("Paths don't have the same drive")
        iv.os.path.commonpath = raising
        try:
            self.assertFalse(iv.path_within("C:/pub/cache/x", "D:/dev/inkbeat"))
        finally:
            iv.os.path.commonpath = orig

    def test_missing_config_is_tool_error(self):
        d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, d, ignore_errors=True)
        self.assertEqual(iv.main(["licenses", "--app", d]), 2)


class TokenTests(unittest.TestCase):
    def test_known_ratios(self):
        self.assertAlmostEqual(iv.contrast_ratio("#000000", "#FFFFFF"), 21.0, places=2)
        self.assertAlmostEqual(iv.contrast_ratio("#777777", "#FFFFFF"), 4.48, places=2)

    def test_repo_tokens_pass_aa(self):
        path = os.path.join(HERE, "..", "..", "spec", "design_tokens.json")
        self.assertEqual(iv.main(["tokens", path]), 0)

    def test_low_contrast_fails(self):
        d = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, d, ignore_errors=True)
        theme = {"background": "#101216", "panel": "#191C22", "raised": "#242832", "text": "#F2F4F7",
                 "muted": "#3A3F4A", "accent": "#9AB8FF", "onAccent": "#101216", "danger": "#F28B82",
                 "success": "#79C7A4"}
        p = os.path.join(d, "t.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump({"dark": theme, "light": theme}, f)
        self.assertEqual(iv.main(["tokens", p]), 1)


if __name__ == "__main__":
    unittest.main()
