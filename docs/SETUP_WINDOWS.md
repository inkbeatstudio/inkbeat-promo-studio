# Налаштування Windows-ноутбука для M0 (усе безкоштовне)

Ціль: зібрати й запустити hello app на Windows і на фізичному Android-телефоні, а логи принести в наступний чат. Нічого не публікується і не оплачується.

## 1. Встановити (один раз)
| Компонент | Де взяти | Примітка |
|---|---|---|
| Git for Windows | git-scm.com | |
| Flutter **3.50.2** stable | docs.flutter.dev → Install → Windows; або `git clone -b 3.50.2 https://github.com/flutter/flutter.git C:\dev\flutter` | Шлях без пробілів і кирилиці. Додати `C:\dev\flutter\bin` у PATH |
| Visual Studio 2022 Community (або Build Tools) | visualstudio.microsoft.com | Workload **Desktop development with C++**. Community безкоштовна для індивідуальних розробників — перевірте умови ліцензії VS для свого випадку |
| Android Studio (поки не потрібно, ADR-0008) | developer.android.com/studio | Через SDK Manager: Android SDK Platform (остання), Command-line Tools, Build-Tools, Platform-Tools. Емулятор не потрібен (8 ГБ RAM) |
| Python 3.8+ | python.org | Лише для `tools/verify` |
| ffmpeg (з ffprobe) | будь-яка офіційна збірка з ffmpeg.org | Лише інструмент перевірки, у застосунок не входить |

Потім:
```
flutter config --no-analytics
flutter doctor --android-licenses
```
Увімкнути **Developer Mode** (Параметри → Для розробників). На телефоні — «Параметри розробника» → «Налагодження USB», підключити кабелем, підтвердити ключ.

## 2. Діагностика
Розпакуйте репозиторій у шлях без пробілів (напр. `C:\dev\inkbeat`). У PowerShell:
```
cd C:\dev\inkbeat
powershell -ExecutionPolicy Bypass -File tools\doctor.ps1
```
Скрипт нічого не змінює. Він покаже PASS/WARN/FAIL і збереже `build-logs\doctor-*.json` — включно з переліком H.264/AAC енкодерів Media Foundation (головний ризик експорту на LTSC 2019).

## 3. Gate M0
```
powershell -ExecutionPolicy Bypass -File tools\bootstrap.ps1
```
Що робить: перевіряє версію Flutter → `flutter create` додає папки windows/android/ios (не чіпаючи `lib/` і `test/`) → `pub get` → `analyze` → `test` → аудит ліцензій → `build windows` і запуск exe на 8 с. Android-кроки (збірка APK, встановлення на телефон, запуск) — лише з ключем `-Android`, на пізнішому етапі. Логи: `build-logs\m0-<час>\`.

> Package ID за замовчуванням `app.inkbeat.inkbeat_studio`. Якщо хочете інший — `-Org com.yourname` під час **першого** запуску. Після публікації в магазині змінити неможливо.

## 4. Що принести в наступний чат
- `build-logs\doctor-*.json`
- `build-logs\m0-*\summary.json` і логи кроків зі статусом FAIL
- скриншот застосунку на Windows і на телефоні
- `git status` (щоб бачити, які файли згенерував `flutter create`)

Не надсилайте keystore, сертифікати, особисту музику.

## 5. Перевірка інструментів перевірки (необов'язково)
```
python -I tools\verify\test_inkbeat_verify.py
```
Має завершитися `OK` (22 тести) — це доводить, що probe/sync-інструменти працюють і на вашій машині.
