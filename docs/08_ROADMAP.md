# Послідовність реалізації
M0: environment doctor, git, Flutter stable, Windows C++ workload, Android SDK/JDK compatible with generated Gradle, actual device, dependency audit, ADR, codec probe. Gate: hello app builds and runs on Windows/Android; iOS CI feasibility recorded.
M1: vertical slice image+audio, trim, title, save/reopen, preview, actual MP4, cancel. Gate: independent media probe and sync test. No other features before pass.
M2: scene graph, timeline, text, 10–12 templates, undo, project migration, responsive UI. Gate: golden tests and all templates export.
M3: DSP, beat grid, visualizers, hook finder. Gate: synthetic and real track tests; manual corrections.
M4: lyric editor, optional offline model, motion effects. Gate: UA/EN test, low-resource benchmark, manual fallback.
M5: rhythm video, campaign queue, brand kit, captions, calendar, share. Gate: 10-job batch with interruption recovery.
M6: beta on Windows/Android, iOS adapter and device tests, accessibility, security, store docs, installer. Gate: release checklist, no critical defects. Start with 5–10 volunteer musicians and measure export success and feedback before charging.
Later: optional advanced models, 4K/60, interactive games, cloud, billing, marketplace. Each separate ADR and cost gate. No fixed delivery promise; each milestone may take weeks. Work in small commits; update STATUS, changelog and test evidence each time.
