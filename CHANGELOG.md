# Журнал змін

## 2026-12-06 — M1a, частина 4: інтерфейс
- Екран проєктів, редактор, діалог експорту, сторінка «Про застосунок».
- Аналіз хвилі, прев'ю-програвач (waveOut у `inkbeat_media.dll`) і його самоперевірка.
- Логіка редактора (`EditorModel`) з автозбереженням і тестами; нові віджет-тести екранів.
- Залежність `file_selector 1.1.0` для системних діалогів відкриття і збереження файлів.

## 2026-12-06 — M1a, частина 3: конвеєр експорту
- `inkbeat_media.dll` збирається разом із застосунком Windows.
- `lib/src/media`: FFI-обгортка, обробка звуку (стерео, ресемплінг 48 кГц, обрізка, гучність).
- `lib/src/render`: рендер кадру — обкладинка, заголовок, діагностичний шар синхронізації.
- `lib/src/export`: експорт у фоновому ізоляті з прогресом і скасуванням, атомарне збереження результату.
- Тести: обробка звуку, рендер; наскрізний тест `integration_test/export_e2e_test.dart`; `tools/e2e_export.ps1`.
- Аудит ліцензій: власні пакети репозиторію — FIRST-PARTY.

## 2026-12-06 — M1a, частина 2: перевірено на Windows
- Ядро: 39/39 тестів на Windows. Медіамодуль зібрався, усі перевірки самотесту PASS.
- Вимкнено B-кадри програмного H.264 (усуває зсув на 1 кадр).
- Точна перемотка стиснутого аудіо (декодування з початку з пропуском семплів).
- Посилено самоперевірку: синхронізація ≤5 мс для вирівняного вмісту, перемотка = декодування з початку.

## 2026-12-06 — M1a, частина 2: медіамодуль Windows
- `native/windows/media`: `inkbeat_media.dll` (декодування аудіо, кодування MP4 H.264/AAC через Media Foundation), тестова програма `inkbeat_media_selftest`.
- `tools/native_selftest.ps1`: збірка, кодування 15/30/60 с, `probe` + `sync`, декодування фікстур, перевірка пошкоджених файлів.
- ADR-0003 уточнено: FFI замість platform channel, власне перетворення кольору.

## 2026-12-06 — M1a, частина 1: ядро проєкту
- `packages/project_core`: FrameRate і цілочисельна математика кадрів/семплів, модель проєкту v1 (сумісна з spec/project.example.json), JSON-кодек із валідацією та збереженням невідомих полів, SHA-256 без залежностей, безпечні імена файлів, сховище з атомарним збереженням, `.bak` і відновленням, імпорт файлів із дедуплікацією.
- `bootstrap.ps1`: кроки core_pub_get, core_analyze, core_test.
- ADR-0005, ADR-0006 прийнято.

## 2026-12-06 — M0 (Windows) завершено
- Gate M0 на Windows 10 LTSC 2019: усі кроки `bootstrap.ps1` PASS.
- Платформні папки Windows/Android/iOS і `pubspec.lock` у репозиторії.
- Власна іконка Windows (панама), заголовок вікна «InkBeat Promo Studio», метадані exe; назва InkBeat на Android/iOS; без шаблонних коментарів і README Flutter.
- `tools/brand/make_icons.py` — генератор іконки без сторонніх бібліотек.
- Мова інтерфейсу за системною локаллю.

## 2026-12-06 — M0 (gate не закрито)
### Додано
- Blueprint v1.0, правила розробки (CONTRIBUTING.md), стартове завдання (docs/00_START.md).
- `tools/toolchain.json`: Flutter 3.50.2 stable (framework 7ba05ddf9b7a, engine 243fd893673d), Android minSdk 24, VS 2022 C++.
- ADR 0001–0007, аналіз конфліктів і ризиків (`docs/11_M0_ANALYSIS.md`).
- `tools/verify/inkbeat_verify.py`: `fixtures`, `probe`, `sync`, `licenses`, `tokens` + 22 тести.
- `tools/doctor.ps1`: діагностика Windows, Android-пристрою, H.264/AAC енкодерів Media Foundation.
- `tools/bootstrap.ps1`: прогін gate M0 з логами.
- `apps/studio`: hello app без сторонніх пакетів + віджет-тести і тест токенів.
- `docs/SETUP_WINDOWS.md`, `docs/GITHUB.md`, `docs/TESTING.md`, `tests/fixtures/README.md`.
### Змінено
- `spec/design_tokens.json`: danger/success/onAccent; для світлої теми raised/muted/danger/success (усі пари ≥4,5:1).
- `spec/features.json`: F00 (M0); F01 — пропозиція M1a/M1b.
- Код без коментарів (правило CONTRIBUTING.md).
### Виправлено
- `doctor.ps1`, `bootstrap.ps1`: ASCII + UTF-8 BOM — Windows PowerShell 5.1 неправильно читав UTF-8 без BOM.
### Змінено (платформи)
- ADR-0008: спочатку Windows; Android/iOS після M1. `bootstrap.ps1`: Android-кроки лише з `-Android`; `doctor.ps1`: Android SDK — WARN.
### Виправлено (bootstrap)
- `licenses`: ліцензія пакетів Flutter SDK без власного LICENSE береться з кореня SDK.
- `doctor.ps1`: перевіряє workload «Desktop development with C++» і «C++ CMake tools for Windows», як вимагає Flutter.
### Перевірено
- `doctor.ps1` на Windows 10 LTSC 2019: H.264 (Quick Sync + програмний) і AAC енкодери доступні.
