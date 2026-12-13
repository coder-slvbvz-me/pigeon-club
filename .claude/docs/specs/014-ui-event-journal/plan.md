# 014 — План: журнал подій

## Підхід
Read-дія над `RawEvent` з keyset-пагінацією Ash (`page: [keyset: ...]`) і фільтрами як аргументами. LiveView streams (`stream/3`) для ефективного додавання нових рядків зверху.

## Кроки
1. (Опційно) `duplicate_count` у `RawEvent`: при дублікаті `UPDATE ... SET duplicate_count = duplicate_count + 1` замість no-op — тоді 004 трохи змінюється.
2. `EventLogLive` (`/ui/events`) з фільтрами в URL params (`handle_params`).
3. Payload через `<details>` + `Jason.encode!(pretty: true)`.

## Файли
`lib/pigeon/club/raw_event.ex` (read action), `lib/pigeon_web/live/event_log_live.ex`.

## Як реалізовано
- `RawEvent` отримав `timer_id` / `race_id` (копія з payload для фільтрів, з індексами), `duplicate_count` і `last_duplicate_at`. Міграція згенерована `mix ash.codegen raw_event_journal`; вручну додано лише заповнення `timer_id` / `race_id` для подій, збережених раніше.
- Повтор збільшує лічильник атомарним `UPDATE` поза транзакцією прийому (best effort: збій лічильника не перетворює дублікат на помилку для відправника) і шле `{:event_duplicate, ...}` лише в топік `events`, бо результати не змінюються.
- Read-дія `:journal` з фільтрами-аргументами й keyset-пагінацією; `EventLogLive` на streams: нові події вставляються зверху (`newer_than`), лічильник повтору оновлюється в рядку на місці.
