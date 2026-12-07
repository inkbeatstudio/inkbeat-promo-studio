# Репозиторій на GitHub

- Репозиторій **приватний**. Публічним — лише окремим рішенням власника.
- Основна гілка `main`; кожен етап — окремі коміти з оновленим STATUS.md, CHANGELOG.md, docs/TESTING.md.
- Не комітити: keystore, сертифікати, токени, `build-logs/`, медіа користувача (усе вже в `.gitignore`).

## Робота на Windows-ноутбуці
```
git clone https://github.com/<власник>/inkbeat-promo-studio.git C:\dev\inkbeat
cd C:\dev\inkbeat
git pull
```
Перед кожним запуском `tools\bootstrap.ps1` — `git pull`, щоб отримати свіжі зміни.

## CI (GitHub Actions)
Підключено 2026-12-08: `.github/workflows/ci.yml`, ADR-0010. Репозиторій публічний, тому хвилини стандартних машин GitHub (Linux, Windows, macOS) безкоштовні. Ліміт витрат за замовчуванням $0: навіть якщо репозиторій стане приватним, оплата не почнеться, просто зупиняться збірки після вичерпання безкоштовних хвилин.

Що виконується на кожен push у `main`:
- `core`, `app`: аналіз, юніт- і віджет-тести, аудит ліцензій;
- `windows`, `android`: збірки (release для Windows, debug APK);
- `ios`: збірка без підпису і `integration_test/device_smoke_test.dart` на симуляторі (одна macOS-задача, бо на macOS-машинах GitHub бувають черги);
- `android-device`, `windows-device`: той самий тест на Android-емуляторі та Windows-машині.

Збірки не публікуються й не зберігаються як артефакти. Результати видно на вкладці Actions репозиторію. Помилки виводяться в анотаціях до коміту.
