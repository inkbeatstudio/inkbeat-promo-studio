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
Не підключено. Для приватного репозиторію план Free дає 2000 хв/міс (Windows рахується ×2, macOS ×10); ліміт витрат за замовчуванням $0, тому після вичерпання хвилин збірки просто зупиняються. Workflow додається лише за згодою власника.
