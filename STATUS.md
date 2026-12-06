# Стан проєкту

**Оновлено:** 2026-12-06 · **Етап:** M0 (Windows) — **gate пройдено 2026-12-06** · **M1 (Windows) — у роботі: M1a частини 1–3 перевірені на Windows; частина 4 (інтерфейс) і M1b (керування проєктами) написані — UNVERIFIED** · **Платформи:** спочатку Windows, iOS і Android — після M1 (ADR-0008) · **M1:** готовий до старту

## Gate M0 (Windows) — PASS
`tools\bootstrap.ps1`, 2026-12-06 19:27, Windows 10 Enterprise LTSC 2019 (17763), i5-8265U, 8 ГБ, Flutter 3.50.2 / Dart 3.14.2: flutter_version, flutter_create, sources_untouched, pub_get, analyze (0 помилок, 5 info), test (24/24), license_audit (25 пакетів, 0 відмов), build_windows, run_windows — **усі PASS**. Платформні папки й `pubspec.lock` закомічено (a3b2b04).

## Що зроблено
| Артефакт | Рівень доказу |
|---|---|
| `tools/verify/inkbeat_verify.py` — фікстури, незалежний MP4-probe, вимірювач A/V sync, аудит ліцензій Dart-пакетів, перевірка контрасту | **VERIFIED-LINUX**: 22/22 тести OK |
| `spec/design_tokens.json` доповнено, усі 32 пари ≥ WCAG AA | **VERIFIED-LINUX** |
| ADR 0001–0007, `docs/11_M0_ANALYSIS.md` (10 конфліктів, 10 ризиків) | документ |
| `tools/toolchain.json` — Flutter 3.50.2 закріплено за тегом | candidate |
| `apps/studio` — hello app + віджет-тести + тест токенів | **VERIFIED-TARGET**: `analyze` PASS, `test` 22/22 PASS на Windows; release-збірка запускається на Windows 10 LTSC 2019 (скриншот 2026-12-06 19:26) |
| `tools/doctor.ps1` | **VERIFIED-TARGET** (Windows 10 LTSC 17763, 2026-12-06): H.264 Quick Sync + програмний H.264, AAC — є |
| `tools/bootstrap.ps1` | **VERIFIED-TARGET**: усі кроки PASS |
| Збірка Windows | **VERIFIED-TARGET** |
| Збірки Android / iOS | відкладено (ADR-0008) |
| Брендинг Windows: заголовок вікна, `app_icon.ico` (панама, `tools/brand/make_icons.py`), метадані exe | зроблено, чекає перевірки на ноутбуці |

Деталі: `docs/TESTING.md`.

## Рішення власника
Прийнято 2026-12-06: ADR-0005 (M1a/M1b), ADR-0006 (візуальний напрям), ADR-0008 (спочатку Windows).

## Відкриті рішення власника
0. Повний план Windows-версії — `docs/12_WINDOWS_PLAN.md` (рішення 2026-12-06: спершу Windows, обсяг — усе до M5).
1. Package ID — `app.inkbeat.inkbeat_studio` чи інший (до публікації обов'язково).
2. CI на GitHub Actions — не підключено (docs/GITHUB.md).

## Наступні кроки
1. `git pull` + `tools\bootstrap.ps1`, `tools\native_selftest.ps1 -Quick`, `tools\e2e_export.ps1`; виміряти час експорту release-збірки.
2. **M1a** (Windows) за ADR-0003/0004:
   1. `packages/project_core` — **VERIFIED-TARGET**: analyze без зауважень, 39/39 тестів;
   2. Windows: `native/windows/media` — DLL з C API (Source Reader → float PCM; Sink Writer H.264/AAC, власне RGBA→NV12 BT.709) + тестова програма + `tools\native_selftest.ps1` — **VERIFIED-TARGET** (усі перевірки PASS; кодування 1080p 1,26–1,37× реального часу); B-кадри вимкнено (sync 0,15 мс, 2,36× реального часу), перемотка стиснутого аудіо точна;
   3. Частина 3 — **VERIFIED-TARGET** (37/37 тестів; наскрізний експорт у застосунку: sync 0,146 мс, скасування, помилки): DLL вбудовано в збірку Windows; FFI-обгортка; обробка звуку (зведення в стерео, windowed-sinc ресемплінг до 48 кГц, точна обрізка, гучність, підрахунок кліпінгу); рендер кадру (обкладинка cover/contain, заголовок, діагностичний шар `sync_flash`); експорт у фоновому ізоляті з чергою ≤3 кадри, прогресом, скасуванням, тимчасовим файлом і атомарним перейменуванням; статичні сцени рендеряться один раз. Перевірка: `bootstrap.ps1` (юніт-тести) + `tools\e2e_export.ps1` (наскрізні експорти в справжньому застосунку + `probe`/`sync`);
   4. Частина 4 — **UNVERIFIED**: екран проєктів (створення, список, пошкоджені/відновлені), редактор (імпорт аудіо з аналізом хвилі й відхиленням < 1 с, фрагмент 15/30/60 с по хвилі й повзунку, обкладинка cover/contain, заголовок, прев'ю 9:16 тим самим рендером, відтворення фрагмента через waveOut, автозбереження, експорт 1080p/720p з діалогом збереження, прогресом, скасуванням, повтором без апаратного прискорення, «Показати у папці»), сторінка «Про застосунок». Залежність `file_selector 1.1.0` (BSD-3-Clause, flutter.dev);
   5. **M1b — VERIFIED-TARGET (ядро 50/50, e2e і самотест PASS; 2 віджет-тести виправлено, чекають повторного запуску)**: пошук, перейменування, дублювання, архів і відновлення, видалення назавжди з підтвердженням, очищення невикористаних файлів, пакет `.inkbeat` з контрольними сумами і захистом від шкідливих архівів; перевірка вільного місця перед експортом; мінімальний розмір вікна. Перевірка: `bootstrap.ps1`, `native_selftest.ps1 -Quick`, `e2e_export.ps1`;
   6. **Windows-випуск (ADR-0009) — UNVERIFIED**: `tools\package_windows.ps1` (інсталятор + портативний ZIP), налаштування, оновлення через GitHub Releases;
   7. **W3 (M2), частина 1 — UNVERIFIED**: схема v2, трансформації й ключові кадри, стиль тексту, операції таймлайну, undo/redo (`packages/project_core`), рендер з анімацією; тести `timeline_test.dart`;
   8. gate M1: `probe` і `sync` PASS для 15/30/60 с, 720/1080, mono/stereo, 44.1/48 kHz на Windows.
4. Після M1 — етап Android та iOS на реальних пристроях (ADR-0008).

## Відомі дефекти / ризики
- Затримка декодерів Windows: AAC +21 мс, MP3 ~+51 мс відносно оригіналу. Усередині застосунку узгоджено (один декодер для всього); компенсація за метаданими (iTunSMPB/LAME) — пізніше.
- Обрізані WAV декодуються частково без помилки — застосунок відхиляє аудіо коротше 1 с.
- Flutter 3.47+ позначив `package:flutter/material.dart` як deprecated на користь пакета `material_ui`: міграцію робимо в M1 після ліцензійного аудиту пакета.
- Іконки Android/iOS ще стандартні Flutter — замінити на Android/iOS-етапі.
- Dart- і PowerShell-код ще не компілювався: можливі дрібні помилки на першому запуску.
- Драйвер Intel UHD 620 датований 2019 р.: апаратний H.264 може бути нестабільним — тримати програмний fallback.
- Inno Setup просить комерційну ліцензію для комерційного використання (ADR-0007).
- Цілі продуктивності (docs/07) не виміряно.

## Як продовжити
Прочитати CONTRIBUTING.md, STATUS.md, docs/ (з adr/ і 11_M0_ANALYSIS.md), spec/. Перевірити логи з build-logs, довести M0 до gate, потім M1a. Рівні доказів — ADR-0002.
