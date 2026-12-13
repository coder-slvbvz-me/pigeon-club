# Specs

Специфікації фіч. Кожна фіча — окрема папка `NNN-feature-name/` з трьома файлами:

| Файл | Що містить |
|---|---|
| `spec.md` | **Що** робимо і як перевірити: мета, скоуп, вимоги, критерії приймання |
| `plan.md` | **Як** робимо: підхід, ключові рішення, файли, ризики |
| `tasks.md` | Атомарні задачі-чекбокси `NNN-XX` у порядку виконання; кожна закінчується зеленими тестами |
Номер задає порядок реалізації; залежності вказані в кожному spec.

Джерела: [IDEA](../IDEA.md) · [ARCH](../ARCH.md) · [INFRA](../INFRA.md) · [DESIGN](../DESIGN.md)

Пріоритети: **P0** — обов'язково (вимоги брифу), **P1** — якщо лишиться час у межах 4 год, **P2** — поза рамками, описано для повноти.

| # | Spec | Пріоритет | Залежить від |
|---|---|---|---|
| 001 | [project-skeleton](001-project-skeleton/spec.md) | P0 | — |
| 002 | [docker-infra](002-docker-infra/spec.md) | P0 | 001 |
| 003 | [data-model](003-data-model/spec.md) | P0 | 001 |
| 004 | [event-ingest](004-event-ingest/spec.md) | P0 | 003 |
| 005 | [clock-correction](005-clock-correction/spec.md) | P0 | — (чистий модуль) |
| 006 | [ring-resolution](006-ring-resolution/spec.md) | P0 | — (чистий модуль) |
| 007 | [race-results](007-race-results/spec.md) | P0 | 003, 005, 006 |
| 008 | [simulator](008-simulator/spec.md) | P0 | 002, 004 |
| 009 | [verification](009-verification/spec.md) | P0 | 007, 008 |
| 010 | [ui-races](010-ui-races/spec.md) | P0 | 007 |
| 011 | [ui-result-breakdown](011-ui-result-breakdown/spec.md) | P1 | 010 |
| 012 | [ui-timer-timeline](012-ui-timer-timeline/spec.md) | P1 | 005, 010 |
| 013 | [ui-bird-history](013-ui-bird-history/spec.md) | P2 | 007, 010 |
| 014 | [ui-event-journal](014-ui-event-journal/spec.md) | P2 | 004, 010 |
| 015 | [repo-handoff](015-repo-handoff/spec.md) | P0 | усі P0 |
| 016 | [ui-data-grid](016-ui-data-grid/spec.md) | P1 | 010–014 |

## Шаблон `spec.md`

```
# NNN — Назва
Пріоритет · Залежить від · Посилання на docs/
## Мета
## Скоуп (входить / не входить)
## Вимоги
## Критерії приймання   ← чекбокси, кожен перевіряється тестом або командою
## Тести
## Відкриті питання / припущення
```

## Шаблон `plan.md`

```
# NNN — План: назва
## Підхід
## Ключові рішення / алгоритм
## Файли
## Ризики
```

## Шаблон `tasks.md`

```
# NNN — Задачі
- [ ] NNN-01 ...
- [ ] NNN-XX Коміт: «...»
```

## Процес

1. Прочитати `spec.md` → `plan.md`.
2. Виконувати `tasks.md` згори вниз, відмічаючи чекбокси.
3. Нове рішення чи припущення — записати в `plan.md` і в `docs/` (ARCH §8 / ASSUMPTIONS).
4. Spec виконано, коли всі критерії приймання в `spec.md` відмічені й тести зелені.
