# Як зібрати і випустити InkBeat

## Автоматично (GitHub Actions, безкоштовно)
1. Підняти версію в `apps/studio/pubspec.yaml` (`version: x.y.z+n`, n — завжди більше за попереднє) і `apps/studio/lib/src/version.dart`.
2. Описати зміни в `docs/release-notes/x.y.z.md`. Цей текст користувачі бачать у вікні оновлення як «Що нового».
3. На GitHub: вкладка **Actions** → **release** → **Run workflow** → **Run workflow**. Можна також надіслати тег `vx.y.z`. `.github/workflows/release.yml` збирає `Setup.exe`, портативний ZIP, Android APK і `SHA256SUMS.txt` і створює **чернетку** випуску. Її бачить тільки власник.
4. Власник завантажує файли з чернетки, перевіряє і натискає **Publish release**. Тільки після цього встановлені програми побачать оновлення.

Android-ключ підпису зберігається в секретах репозиторію (Settings → Secrets and variables → Actions):
`ANDROID_KEYSTORE_BASE64` (вміст `ANDROID_KEYSTORE_BASE64.txt`) і `ANDROID_KEYSTORE_PASSWORD`. Без них APK підписується тимчасовим ключем і отримує в назві `-test`: такий APK не можна буде оновити постійною версією без перевстановлення. Файл ключа `inkbeat-release.jks` і пароль треба зберігати в надійному місці, бо без них неможливо випускати оновлення Android-версії.


## Збірка (на ноутбуці)
1. Один раз: встановити Inno Setup 6 (безкоштовно, https://jrsoftware.org/isdl.php) з українською мовою інсталятора.
2. Підняти версію в `apps/studio/pubspec.yaml` (`version: x.y.z+n`) і `apps/studio/lib/src/version.dart` (`appVersion`).
3. `tools\package_windows.ps1` — release-збірка, перевірка файлів, середовище Visual C++ поруч із програмою, портативний архів, інсталятор, `SHA256SUMS.txt`. Результат — у `dist\`.
4. Перевірити інсталятор: встановлення, запуск, видалення (проєкти в `%APPDATA%\InkBeat` мають лишитися).

## Публікація (лише з дозволу власника)
GitHub Release з тегом `vx.y.z` (не чернетка, не pre-release) і трьома файлами з `dist\`:
`InkBeat-Promo-Studio-Setup-x.y.z.exe`, `InkBeat-Promo-Studio-Portable-x.y.z.zip`, `SHA256SUMS.txt`.
Опис випуску показується користувачам у вікні оновлення як «Що нового».
