# Журнал тестування

Рівні доказів — див. docs/adr/0002. Кожен запис: дата, середовище, команда, результат, артефакт.

## 2026-12-06 — M0, Linux-машина розробки (Ubuntu 24.04, Python 3.13.18, ffmpeg 6.1.1)

| Що | Команда | Результат | Рівень |
|---|---|---|---|
| Самотести інструментів перевірки (22) | `python3 -I tools/verify/test_inkbeat_verify.py -v` | **OK, 22/22**, 27,5 с | VERIFIED-LINUX |
| ↳ probe: коректний 1080×1920 30 fps H.264/AAC 10 с | (у тестах) | PASS, 300 кадрів, CFR-відхилення 0,001 мс | VERIFIED-LINUX |
| ↳ probe: неправильні розмір / тривалість / чорні кадри / без аудіо / обрізаний файл | (у тестах) | кожен — FAIL відповідної перевірки | VERIFIED-LINUX |
| ↳ sync: синхронний flash/click | (у тестах) | PASS, середній зсув +0,15 мс, 11 пар | VERIFIED-LINUX |
| ↳ sync: аудіо запізнюється на 120 мс | (у тестах) | FAIL, виміряно +120,15 мс | VERIFIED-LINUX |
| ↳ sync: аудіо випереджає на 60 мс | (у тестах) | FAIL, виміряно −59,85 мс (знак правильний) | VERIFIED-LINUX |
| ↳ licenses: MIT/BSD/Apache → PASS; GPL і пакет без LICENSE → FAIL | (у тестах) | як очікувалось | VERIFIED-LINUX |
| Контраст токенів WCAG AA (32 пари) | `python3 -I tools/verify/inkbeat_verify.py tokens spec/design_tokens.json` | PASS; мінімум 4,56:1 (light success на raised) | VERIFIED-LINUX |
| Генерація фікстур | `... fixtures --out <dir>` | 16 файлів + manifest; m4a=aac 48k/2, mp3 44.1k/2, jpg 1080×1920 | VERIFIED-LINUX |
| Flutter SDK | `git clone -b stable` → `bin/flutter --version` | клон OK (3.50.2); Dart SDK — **BLOCKED** (403 storage.googleapis.com) | BLOCKED |
| `flutter analyze` / `flutter test` для apps/studio | — | не виконувалось: немає Dart SDK | BLOCKED |
| Збірка Windows / Android / iOS | — | немає SDK, ОС і пристроїв | BLOCKED |
| `tools/doctor.ps1`, `tools/bootstrap.ps1` | — | не запускались і не перевірялись синтаксично (на Linux-машині немає PowerShell) | UNVERIFIED |
| Dart-код apps/studio (lib/, test/) | — | написано, не скомпільовано | UNVERIFIED |

Лог: `build-logs/verify-selftest.log` (не комітиться; відтворюється командою вище).


## 2026-12-06 15:30 — M0, Windows-ноутбук (цільова машина)

`powershell -ExecutionPolicy Bypass -File tools\doctor.ps1` — **скрипт відпрацював** (після виправлення кодування, коміт ce4690a). Рівень: VERIFIED-TARGET.

| Перевірка | Результат |
|---|---|
| ОС | Windows 10 Enterprise LTSC, build 17763, 64-bit — PASS |
| CPU / RAM | i5-8265U 4C/8T / 7,9 ГБ — PASS |
| GPU | NVIDIA MX230 (драйвер 32.0.15.8253, 2026-04-15); Intel UHD 620 (драйвер 26.20.100.6911, **2019-05-28**) |
| Диск | 68,8 ГБ вільно на D: — PASS |
| Git | 2.55.0 — PASS |
| Visual Studio C++ | Community 2022 17.14 — PASS |
| Windows SDK | 10.0.26100.0 — PASS |
| **H.264 енкодери MF** | Intel Quick Sync Video H.264 Encoder MFT (апаратний); H264 Encoder MFT (програмний) — PASS |
| **AAC енкодер MF** | Microsoft AAC Audio Encoder MFT — PASS |
| Python / ffprobe | 3.14.7 / 9.0.1 (gyan.dev) |
| Flutter | FAIL — не встановлено |
| Android SDK / adb | FAIL — не встановлено |
| Developer Mode | WARN — вимкнено |
| Java | WARN — не в PATH (достатньо JBR з Android Studio) |

Висновок: експорт H.264/AAC засобами Windows на базовій машині можливий (ризик R2 знято). Драйвер Intel UHD 620 від 2019 р. — апаратний енкодер може поводитись нестабільно; програмний H264 MFT лишається запасним шляхом (ADR-0003).

## 2026-12-06 15:46 — doctor після встановлення Flutter (Windows)
`tools\doctor.ps1`: **No FAIL checks**. Flutter 3.50.2 (framework 7ba05ddf9b7a, Dart 3.14.2) — PASS; Developer Mode — PASS; Android SDK і Java — WARN (Android відкладено, ADR-0008). Рівень: VERIFIED-TARGET.

## 2026-12-06 15:48 — перший `bootstrap.ps1` (Windows)
| Крок | Результат |
|---|---|
| flutter_version | PASS (3.50.2) |
| flutter_create | PASS, 86 файлів (windows/, android/, ios/); `lib/`, `test/`, `pubspec.yaml` не змінено; `analysis_options.yaml` доповнено виключеннями build/ і платформних папок |
| pub_get | PASS |
| analyze | PASS, 5 info: `package:flutter/material.dart` deprecated після 3.47 на користь `package:material_ui` |
| test | **PASS 22/22** (16 матриця розмірів/тексту/тем, тема, ліцензії, touch target, 3 токени) |
| license_audit | FAIL — дефект інструмента: `flutter_test` не має LICENSE у корені пакета (ліцензія в корені SDK). Виправлено, +1 тест |
| build_windows | FAIL — «Unable to find suitable Visual Studio toolchain»; `doctor.ps1` перевіряв лише VC.Tools. Doctor доповнено перевіркою workload NativeDesktop і C++ CMake tools |

Рівень: VERIFIED-TARGET. Перший реальний доказ, що Dart-код застосунку компілюється і тести проходять.

## 2026-12-06 19:26 — release-збірка запущена на Windows
Після встановлення в Visual Studio workload «Desktop development with C++» і «C++ CMake tools» застосунок зібрано (`flutter build windows --release`) і запущено на Windows 10 Enterprise LTSC 2019 (build 17763): вікно 1536×801 логічних px, pixel ratio 1,25, Dart 3.14.2, режим release. Підтверджено скриншотом. Рівень: VERIFIED-TARGET.

Знайдені дефекти:
- Мова інтерфейсу англійська при системній `uk-UA`: `S.of` брав локаль MaterialApp (за замовчуванням en-US), а не системну. Виправлено + 2 віджет-тести (uk/en).
- Заголовок вікна `inkbeat_studio` та іконка Flutter — шаблон `flutter create`; замінити після коміту платформних папок.
- Рядок «windows · windows» дублювався — залишено одне значення.

## 2026-12-06 19:27 — gate M0 (Windows): PASS
`tools\bootstrap.ps1` → `build-logs\m0-20261206-192725\summary.json`: усі кроки PASS (flutter_version, flutter_create, sources_untouched, android_min_sdk_line, pub_get, analyze, test 24/24, license_audit 25/0, build_windows, run_windows). Рівень: VERIFIED-TARGET.

## 2026-12-06 — іконка Windows
`python -I tools/brand/make_icons.py --ico apps/studio/windows/runner/resources/app_icon.ico`: 9 розмірів (16–256), PNG-в-ICO; перевірено ffprobe і візуально (256 і 32 px). Рівень: VERIFIED-LINUX; вигляд у Windows — чекає перевірки.

## 2026-12-06 19:49 — M1a частина 1 (ядро) на Windows
`bootstrap.ps1`: `core_analyze` — No issues found; `core_test` — **39/39 PASS**; решта кроків PASS. Рівень: VERIFIED-TARGET.

## 2026-12-06 19:50 — M1a частина 2 (медіамодуль) на Windows, перший прогін
`tools\native_selftest.ps1` → `build-logs\native-20261206-195026\summary.json`. DLL і тестова програма зібрались з першої спроби (VS 2022, CMake з VS). Рівень: VERIFIED-TARGET.

| Перевірка | Результат |
|---|---|
| Кодування 1080×1920 30 с, програмний H.264 | 23,8 с (1,26× реального часу); probe PASS; sync: середній зсув **−33,19 мс** (рівно 1 кадр) |
| 720×1280 15 с, програмний | 5,5 с (2,72×); probe PASS; sync −33,19 мс |
| 1080×1920 30 с, Quick Sync | 21,9 с (1,37×); probe PASS; sync **+0,15 мс** |
| 1080×1920 60 с, програмний | 46,7 с (1,29×); probe PASS; sync −33,19 мс |
| WAV 48k stereo / 44.1k mono / кирилична назва | точна кількість семплів; перший клік +0,15 мс; після seek +0,15 мс |
| M4A (AAC) | перший клік +21,48 мс (= 1024 семпли priming AAC); після seek +21,48 мс |
| MP3 | перший клік +51,32 мс; **після seek +39,30 мс** (неточна перемотка) |
| Порожній / текстовий / випадкові байти | чиста помилка `cannot open audio file`, без збою |
| Обрізаний WAV | Windows декодує 250 семплів без помилки (WARN) |

Виправлення за результатами (чекають повторного прогону):
- Програмний H.264: зсув на 1 кадр — B-кадри без компенсації в MP4. Встановлено `CODECAPI_AVEncMPVDefaultBPictureCount = 0`. Поріг синхронізації в самоперевірці для синтетичного вирівняного вмісту посилено до 5 мс.
- Стиснуте аудіо: перемотка через декодування з початку з точним пропуском семплів; самоперевірка вимагає збігу результату перемотки з декодуванням з початку (±1 мс) для всіх форматів.
- Затримка декодера (AAC 21 мс, MP3 ~51 мс) однакова для хвилі, прев'ю, обрізки й експорту — синхронізацію в застосунку не порушує; розбіжність з іншими програмами зафіксовано як відоме обмеження.
- `probe`: попередження `video_starts_at_zero`.

## 2026-12-06 20:02 — медіамодуль після виправлень: PASS
`native_selftest.ps1 -Quick` → `build-logs\native-20261206-200202\summary.json`. Рівень: VERIFIED-TARGET.
- Програмний H.264 без B-кадрів: sync **+0,15 мс** (було −33,19); 1080×1920 30 с за 12,7 с (**2,36×** реального часу, було 1,26×); 720×1280 15 с — 5,83×.
- Quick Sync: +0,15 мс, 2,85×.
- MP3: перший клік 51,32 мс, після перемотки 51,32 мс (точна перемотка працює); M4A 21,48 / 21,48.
- Обрізаний WAV — WARN (правило мінімальної тривалості — в UI).

## 2026-12-06 — M1a частина 3: попередня перевірка алгоритмів на Linux
Python-порт ресемплера (той самий алгоритм, що й у `audio_pipeline.dart`): клік 44,1→48 кГц — 1000,136 → 1000,146 мс; амплітуда синуса 1 кГц 0,5 → 0,5; DC 0,5 → 0,5; обрізка зі зсувом — побітово однаково; 30 кГц при 96→48 кГц — пік 2·10⁻⁵ (−88 дБ). Рівень: VERIFIED-LINUX. Dart-код частини 3 — UNVERIFIED до запуску на Windows.

## 2026-12-06 20:15–20:25 — M1a частина 3 на Windows
`bootstrap.ps1`: analyze 0 помилок (2 info у тестах — виправлено); `test` **37/37 PASS** (обробка звуку, рендер, віджети); core 39/39; build_windows і run_windows PASS. `license_audit` — FAIL через дефект інструмента (`os.path.commonpath` для шляхів на різних дисках C:/D:) — виправлено + тест.

`tools\e2e_export.ps1` (debug-збірка застосунку, `integration_test`) → `build-logs\e2e-20261206-202335`. Рівень: VERIFIED-TARGET.
| Сценарій | Результат |
|---|---|
| 1080×1920 30 с, WAV 48 кГц, програмний H.264 | 900 кадрів за 60,4 с (debug); **sync +0,146 мс** (29 пар); probe — FAIL лише «чорний кадр» (очікувано для темного діагностичного відео) |
| Обрізка з 5,5 с, WAV 44,1 кГц моно → 720×1280 15 с, Quick Sync, кирилична назва | 14,8 с; **sync +0,146 мс** (15 пар); probe — лише «чорний кадр» (очікувано) |
| Обкладинка + заголовок, MP3 → 1080×1920 15 с, Quick Sync | 27,6 с; **probe PASS** (не чорне, не тихе) |
| Скасування на 60-му кадрі | ExportCancelled, файлів не залишилось |
| Проєкт без аудіо | «The project has no audio track.», файл не створено |

Виправлено: `--allow-black` для діагностичних сценаріїв у `e2e_export.ps1`; явне приведення типу (попередження C4245). Швидкість виміряна в debug-збірці (Dart JIT); release-вимірювання — у частині 4.

## 2026-12-06 21:00–21:25 — M1a частина 4 на Windows (перший запуск)
- `native_selftest -Quick`: усе PASS, включно з новим `player` (позиція 47566 через 0,5 с від кадру 24000; кінець 96000). Програмний H.264 1080p 30 с — 14,4 с.
- `license_audit`: 49 пакетів (з `file_selector` і залежностями), 0 відмов.
- Release-застосунок запущено: екран редактора з реальним WAV (2:41), хвилею, фрагментом 30 с, обкладинкою, заголовком — працює (скриншоти власника).
- `test`: 5 падінь. Причини: (1) `TextEditingController` діалогу «Новий проєкт» звільнявся до завершення анімації закриття → каскадні збої наступних віджет-тестів; (2) перегони автозбереження — паралельні збереження в один тимчасовий файл і втрата правок, зроблених під час збереження (файл лишався відкритим під час прибирання тесту). Виправлено: діалог-власник контролера; серіалізація збережень зі збереженням пізніших правок; тест на 20 швидких правок; стійке прибирання тимчасових папок.

## 2026-12-06 — M1b (керування проєктами): написано, чекає перевірки на Windows
- Нові тести ядра `packages/project_core/test/package_test.dart`: CRC-32 за еталоном (`123456789` → `CBF43926`), запис/читання ZIP (3 МБ + порожній файл, UTF-8 імена), читання deflate- і stored-записів архіву, створеного Python `zipfile`, відмова при дублікаті, перевищенні ліміту і пошкодженій CRC; пакет `.inkbeat` — експорт/імпорт, zip-slip (`../../evil.txt`), підмінений байт файлу, файл не-пакет; дублювання, архів/відновлення/видалення назавжди, очищення невикористаних файлів.
- Віджет-тест: пошук, архів, видалення назавжди з підтвердженням, перейменування, дублювання через меню проєкту.
- `native_selftest.ps1`: перевірки `free_space` (вільне місце в TEMP, `ib_version` ≥ 2) і `free_space_bad_path` (чиста помилка для неіснуючої папки).
- `e2e_export.ps1`: новий сценарій `sync_1080_60s` (probe + sync) і `no_space` (експорт зупиняється до кодування, файл не створюється).
- Рівень доказу: **UNVERIFIED** — на машині розробки немає Dart SDK і Windows; запуск: `tools\bootstrap.ps1`, `tools\native_selftest.ps1 -Quick`, `tools\e2e_export.ps1`.

## 2026-12-06 21:45–21:52 — M1b на Windows (коміт 4cecbcc)
- `bootstrap.ps1`: analyze PASS (9 info про deprecated `material.dart`), **ядро 50/50 тестів PASS** (ZIP, пакети `.inkbeat`, zip-slip, підміна байта, дублювання, архів, видалення, очищення), license_audit 49 пакетів / 0 відмов, release-збірка 27,4 МБ запускається. Застосунок: 46/48 — 2 падіння віджет-тестів.
- Причина падінь — у тестах: пошук тексту знаходив назву в полі редактора/діалогу, що ще закривався, і тест ішов далі до оновлення списку (а далі `pumpAndSettle` чекав на нескінченний індикатор зайнятості). Виправлено: пошук лише в рядках списку проєктів, очікування закриття редактора і зникнення індикатора.
- `native_selftest.ps1 -Quick`: **усе PASS**, нові `free_space` (12,2 ГБ у TEMP) і `free_space_bad_path`.
- `e2e_export.ps1`: **усе PASS**. Новий сценарій 60 с 1080p (Quick Sync): 1800 кадрів, **sync 0,146 мс** (59 пар), probe PASS; `no_space` — експорт зупинено до кодування. Швидкість у debug-збірці 0,9–1,6× реального часу.

## 2026-12-06 22:05 — налаштування, оновлення, W3 частина 1 (коміт f1cc92c)
- Ядро: **68/68 PASS** — нові тести анімації, ключових кадрів, операцій таймлайну, undo/redo, міграції схеми v1→v2, стилю тексту.
- Застосунок: 59/60. Пройшли тести оновлень (SemVer, розбір випуску, завантаження з перевіркою SHA-256 і скасуванням через локальний HTTP-сервер), налаштувань, екрана налаштувань, меню проєктів, рендеру з новим стилем тексту. Release-збірка 27,9 МБ запускається.
- 1 падіння в тесті: читання `settings.json` у циклі без кроків тестового годинника — збереження не встигало виконатися. Виправлено (очікування з кроками `pump`).
