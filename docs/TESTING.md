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

## Наступний запис має бути з машини власника
`tools/doctor.ps1` → `tools/bootstrap.ps1` (див. docs/SETUP_WINDOWS.md).
