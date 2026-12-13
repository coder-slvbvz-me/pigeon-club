# 014 — План: журнал подій

## Підхід
Read-дія над `RawEvent` з keyset-пагінацією Ash (`page: [keyset: ...]`) і фільтрами як аргументами. LiveView streams (`stream/3`) для ефективного додавання нових рядків зверху.

## Кроки
1. (Опційно) `duplicate_count` у `RawEvent`: при дублікаті `UPDATE ... SET duplicate_count = duplicate_count + 1` замість no-op — тоді 004 трохи змінюється.
2. `EventLogLive` (`/ui/events`) з фільтрами в URL params (`handle_params`).
3. Payload через `<details>` + `Jason.encode!(pretty: true)`.

## Файли
`lib/pigeon/club/raw_event.ex` (read action), `lib/pigeon_web/live/event_log_live.ex`.
