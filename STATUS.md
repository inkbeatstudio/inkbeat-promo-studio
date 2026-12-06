# Стан проєкту

**Оновлено:** 2026-12-06 · **Етап:** M0 (Windows) — у роботі, **gate не пройдено** · **Платформи:** спочатку Windows, iOS і Android — після M1 (ADR-0008) · **M1:** не розпочато (лише після gate M0, див. CONTRIBUTING.md і docs/00_START.md)

## Чому M0 не закрито
Gate M0 = «hello app збирається і запускається на Windows» (ADR-0008). Поки що код писався на Linux-машині без Windows, Android-пристрою і без доступу до Dart SDK (мережеві обмеження, див. ADR-0002). Тести не імітувались — нижче чесні рівні доказів.

## Що зроблено
| Артефакт | Рівень доказу |
|---|---|
| `tools/verify/inkbeat_verify.py` — фікстури, незалежний MP4-probe, вимірювач A/V sync, аудит ліцензій Dart-пакетів, перевірка контрасту | **VERIFIED-LINUX**: 22/22 тести OK |
| `spec/design_tokens.json` доповнено, усі 32 пари ≥ WCAG AA | **VERIFIED-LINUX** |
| ADR 0001–0007, `docs/11_M0_ANALYSIS.md` (10 конфліктів, 10 ризиків) | документ |
| `tools/toolchain.json` — Flutter 3.50.2 закріплено за тегом | candidate |
| `apps/studio` — hello app + віджет-тести + тест токенів | **VERIFIED-TARGET**: `analyze` PASS, `test` 22/22 PASS на Windows; release-збірка запускається на Windows 10 LTSC 2019 (скриншот 2026-12-06 19:26) |
| `tools/doctor.ps1` | **VERIFIED-TARGET** (Windows 10 LTSC 17763, 2026-12-06): H.264 Quick Sync + програмний H.264, AAC — є |
| `tools/bootstrap.ps1` | **UNVERIFIED** |
| Збірки Windows / Android / iOS | **BLOCKED** до запуску на ноутбуці |

Деталі: `docs/TESTING.md`.

## Відкриті рішення власника
1. ADR-0005 — розділення M1 на M1a / M1b.
2. ADR-0006 — візуальний напрям.
   (ADR-0008 «спочатку Windows» — прийнято 2026-12-06.)
3. Package ID — `app.inkbeat.inkbeat_studio` чи інший (до публікації обов'язково).
4. GitHub-репозиторій (приватний) і CI — див. docs/GITHUB.md.

## Наступні кроки
1. На Windows-ноутбуці (docs/SETUP_WINDOWS.md): встановити Flutter 3.50.2, увімкнути Developer Mode (VS 2022 C++ і Windows SDK уже є); повторити `tools\doctor.ps1`, потім `tools\bootstrap.ps1`.
2. Виправити помилки за логами `build-logs\doctor-*.json`, `build-logs\m0-*\summary.json`, доки всі кроки bootstrap не стануть PASS.
3. Після gate M0: записати версії ОС/пристроїв і енкодери H.264/AAC → закомітити `pubspec.lock` і платформні папки → **M1a** за ADR-0003/0004:
   1. `packages/project_core`: раціональний час, схема v1 + міграції, атомарне збереження з `.bak`, санітизація імен — з юніт-тестами;
   2. Windows: Source Reader + MF SinkWriter H.264/AAC; `probe` + `sync` на фікстурах;
   4. UI M1a: імпорт → trim → заголовок → прев'ю з аудіо → експорт із прогресом/скасуванням;
   5. gate M1: `probe` і `sync` PASS для 15/30/60 с, 720/1080, mono/stereo, 44.1/48 kHz на Windows.
4. Після M1 — етап Android та iOS на реальних пристроях (ADR-0008).

## Відомі дефекти / ризики
- Flutter 3.47+ позначив `package:flutter/material.dart` як deprecated на користь пакета `material_ui`: міграцію робимо в M1 після ліцензійного аудиту пакета.
- `flutter create` згенерував стандартну іконку Flutter, заголовок вікна `inkbeat_studio` і шаблонний README у `apps/studio` — замінити на власні до будь-якого показу.
- Dart- і PowerShell-код ще не компілювався: можливі дрібні помилки на першому запуску.
- Драйвер Intel UHD 620 датований 2019 р.: апаратний H.264 може бути нестабільним — тримати програмний fallback.
- Inno Setup просить комерційну ліцензію для комерційного використання (ADR-0007).
- Цілі продуктивності (docs/07) не виміряно.

## Як продовжити
Прочитати CONTRIBUTING.md, STATUS.md, docs/ (з adr/ і 11_M0_ANALYSIS.md), spec/. Перевірити логи з build-logs, довести M0 до gate, потім M1a. Рівні доказів — ADR-0002.
