# Як зібрати і випустити Windows-версію

## Збірка (на ноутбуці)
1. Один раз: встановити Inno Setup 6 (безкоштовно, https://jrsoftware.org/isdl.php) з українською мовою інсталятора.
2. Підняти версію в `apps/studio/pubspec.yaml` (`version: x.y.z+n`) і `apps/studio/lib/src/version.dart` (`appVersion`).
3. `tools\package_windows.ps1` — release-збірка, перевірка файлів, середовище Visual C++ поруч із програмою, портативний архів, інсталятор, `SHA256SUMS.txt`. Результат — у `dist\`.
4. Перевірити інсталятор: встановлення, запуск, видалення (проєкти в `%APPDATA%\InkBeat` мають лишитися).

## Публікація (лише з дозволу власника)
GitHub Release з тегом `vx.y.z` (не чернетка, не pre-release) і трьома файлами з `dist\`:
`InkBeat-Promo-Studio-Setup-x.y.z.exe`, `InkBeat-Promo-Studio-Portable-x.y.z.zip`, `SHA256SUMS.txt`.
Опис випуску показується користувачам у вікні оновлення як «Що нового».
