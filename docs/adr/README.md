# Журнал архітектурних рішень (ADR)

Статуси: **Proposed** — запропоновано, чекає доказу на цільовій ОС або згоди власника; **Accepted** — прийнято; **Superseded** — замінено.

| № | Рішення | Статус | Дата |
|---|---|---|---|
| [0001](0001-stack-and-pinning.md) | Flutter 3.50.2 stable, нуль сторонніх пакетів у M0, політика закріплення версій | Accepted (версія — candidate до збірки на Windows/Android) | 2026-12-06 |
| [0002](0002-verification-evidence.md) | Рівні доказів, Linux-сервер без SDK, інструменти перевірки на Python+ffmpeg | Accepted | 2026-12-06 |
| [0003](0003-m1-export-pipeline.md) | M1: спільний Dart evaluator → offscreen кадри → нативні енкодери ОС | Proposed (потрібен бенчмарк на i5-8265U та S21+) | 2026-12-06 |
| [0004](0004-m1-storage-and-packages.md) | M1: JSON-проєкти з атомарним збереженням; кандидати пакетів | Proposed | 2026-12-06 |
| [0005](0005-m1-scope-split.md) | Розділення M1 на M1a (наскрізний гейт) і M1b (решта F01/F02) | Accepted | 2026-12-06 |
| [0006](0006-design-concepts.md) | Візуальний напрям і попередні ескізи | Accepted | 2026-12-06 |
| [0007](0007-windows-installer-risk.md) | Ризик ліцензії Inno Setup, альтернативи інсталятора | Proposed (рішення до M6) | 2026-12-06 |
| [0008](0008-windows-first.md) | Спочатку Windows; iOS і Android — після M1 | Accepted | 2026-12-06 |
| [0009](0009-windows-distribution-and-updates.md) | Інсталятор, портативна версія, оновлення через GitHub Releases | Accepted | 2026-12-06 |
| [0010](0010-mobile-and-ci.md) | Android та iOS на спільному C-інтерфейсі медіа; адаптивний інтерфейс; безкоштовний CI | Accepted | 2026-12-08 |
