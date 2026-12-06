# Реєстр функцій

## M1 — Проєкти
Вимоги: Створення, дублювання, перейменування, пошук, архів, відновлення, імпорт/експорт пакета.
Приймання: Після перезапуску зберігаються всі налаштування; пошкоджений файл не знищує резервну копію.

## M1 — Медіа
Вимоги: MP3 WAV M4A; PNG JPEG; далі FLAC MP4 MOV WebP за capability probe.
Приймання: Некоректний файл має зрозумілу помилку; оригінал незмінний.

## M1 — Експорт
Вимоги: 9:16 1080p30, H.264/AAC, 720p fallback, progress cancel.
Приймання: Файл декодується, правильні розміри, звук, тривалість.

## M2 — Timeline
Вимоги: Trim split snap zoom scrub, шари, undo redo, keyframes position scale opacity rotation.
Приймання: Preview та export збігаються в межах одного кадру для таймінгу.

## M2 — Текст
Вимоги: Шрифти, обведення, тінь, вирівнювання, safe zones, кирилиця, перенесення.
Приймання: Довгі рядки не обрізані, шрифт має fallback.

## M2 — Шаблони
Вимоги: Minimal, vinyl, player, cover, waveform, spectrum, teaser, retro, cinematic, split.
Приймання: Кожен шаблон реально рендериться, редагується, має ліцензію.

## M3 — DSP
Вимоги: FFT, RMS, peak, onset, beat grid, BPM, confidence, ручне виправлення.
Приймання: Синтетичний click track 90/120/140/170 BPM; half/double tempo correction.

## M3 — Hook finder
Вимоги: Енергія, повтори, вокальні акценти, ранжування 10/15/30/60 сек.
Приймання: Показує причини та невпевненість; не гарантує популярність.

## M3 — Visualizer
Вимоги: Bars, circle, wave, particles, bass pulse, smoothing attack/release.
Приймання: Однакові дані аналізу в preview/export, тиша не створює фальшивих ударів.

## M4 — Lyrics
Вимоги: Ручний tap sync, TXT/LRC/SRT/VTT, word timestamps, karaoke, optional Whisper.
Приймання: Редагування таймінгів, імпорт/експорт roundtrip; спів перевіряється вручну.

## M4 — Motion cover
Вимоги: Pan zoom, grain, rain, fog, snow, light leaks, layered parallax.
Приймання: Детермінований seed, обмеження спалахів, плавний цикл.

## M5 — Rhythm
Вимоги: Tiles, Jump, Runner; автоматичне відео, пізніше Play & Record.
Приймання: Події прив’язані до beat grid, фізика незалежна від FPS.

## M5 — Campaign
Вимоги: 3–30 роликів, різні фрагменти, seed, шаблони, черга, повтор невдалих.
Приймання: Немає дублікатів за конфігурацією, частковий збій не втрачає готові файли.

## M5 — Marketing
Вимоги: Локальні шаблони описів UA/EN, календар, CSV/ICS, QR, artist kit.
Приймання: Без LLM/API; редаговані тексти, коректні URL.

## M6 — Release
Вимоги: Windows installer, Android AAB/APK, iOS archive, privacy, accessibility.
Приймання: Реальні пристрої, чисте встановлення, оновлення, видалення.

## Later — Optional
Вимоги: Стеми, локальна LLM, генеративне відео, sync, analytics, магазин шаблонів.
Приймання: Лише після benchmark, ліцензій та бюджету; не частина безкоштовного ядра.
