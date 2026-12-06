# Test fixtures

Fixtures are **generated, not committed** (media files are git-ignored). All content is
original and synthetic — no third-party music or images.

```
python -I tools/verify/inkbeat_verify.py fixtures --out tests/fixtures/generated
```

Produces (see `fixtures_manifest.json` for exact click times):

| File | Purpose |
|---|---|
| `sync_click_48k_stereo_30s.wav` (+15 s, 60 s) | A/V sync gate: 1 kHz clicks every 1.000 s from 1.000 s, sample-exact |
| `sync_click_44.1k_mono_30s.wav` | Resampling 44.1→48 kHz and mono→stereo path |
| `sync_click_48k_stereo_30s.m4a`, `sync_click_44.1k_stereo_30s.mp3` | Compressed import formats (requires ffmpeg) |
| `Ніч у місті — тест 01.wav` | Unicode + spaces in path |
| `tone_220hz_gap_10s.wav` | Silence gap (M3: silence must not create beats) |
| `cover_1080x1920.png/.jpg`, `cover_1000x1000.png`, `cover_640x360.png` | Cover import, fit/fill, aspect handling |
| `corrupt_*.png/.wav/.mp3` | Must give a clear error, never crash, never modify the original |
