# ADR-0001: Стек і закріплення версій

**Статус:** Accepted (номер версії Flutter — candidate, доки hello app не збереться на Windows і Android). **Дата:** 2026-12-06.

## Контекст
docs/04_ARCHITECTURE.md визначає Flutter/Dart UI і вимагає закріпити версії після M0. Цілі: Windows, Android, iOS з одного коду; нуль обов'язкових витрат; без платних SDK.

## Рішення
1. **Flutter stable 3.50.2** (framework `7ba05ddf9b7a…`, engine `243fd893673d…`), записано в `tools/toolchain.json`. Тег звірено з github.com/flutter/flutter 2026-12-06. Ліцензія Flutter — BSD-3-Clause.
2. **Підтримувані цілі** беремо з офіційної таблиці Flutter (перевірено 2026-12-06): Windows 10/11 x64, Android API 24+, iOS (мінімум — за таблицею під час M6). Отже `minSdk 24`. Windows 10 LTSC 2019 (build 17763) формально входить у «Windows 10», але це треба підтвердити запуском (`tools/doctor.ps1`).
3. **M0 hello app не має жодного стороннього пакета** — тільки `flutter` і `flutter_test` з SDK. Кожен пакет додається окремим рішенням із перевіркою ліцензії інструментом `tools/verify/inkbeat_verify.py licenses`, точною версією в `pubspec.yaml` (без `^`) і закомміченим `pubspec.lock`.
4. **Riverpod і drift** лишаються кандидатами (обидва MIT). Додаємо, лише коли з'явиться реальна потреба (див. ADR-0004), а не «про запас».
5. **Rust/C++ через FFI** не вводимо без виміряного вузького місця. Нативний код платформ (C++ на Windows, Kotlin на Android, Swift на iOS) потрібен для медіа — це не FFI-рушій, а адаптери ОС.

## Наслідки
- Оновлення Flutter — лише через новий ADR + повторний прогін тестів M0/M1.
- Якщо на LTSC 2019 Flutter 3.50.2 не запускається, фіксуємо `BLOCKED` і шукаємо сумісну версію з доказом, а не обходимо захист ОС.
