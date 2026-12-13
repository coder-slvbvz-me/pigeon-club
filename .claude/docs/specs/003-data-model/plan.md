# 003 — План: модель даних

## Підхід
Один Ash-ресурс на тип факту, `data_layer: AshPostgres.DataLayer`. Ідемпотентність — через identities + `upsert?`. Міграції — лише через `mix ash.codegen <name>`, без ручних правок (крім крайніх випадків).

## Ключові рішення
- **Простір `timer_id + seq`.** Окрема таблиця `timer_events(timer_id, seq, type)` з unique index. `Arrival`/`TimerReset`/`ClockCheck` створюються в тій самій транзакції після вставки в `timer_events`. Конфлікт (той самий ключ, інший `type`) → помилка 422 у 004. Альтернатива (одна таблиця з усіма timer-подіями) відкинута: різні обов'язкові поля, гірша типізація.
- **Upsert без оновлення.** `upsert_fields: []` → перша версія події перемагає; дублікат не змінює даних.
- **`Race` + `Entry` атомарно.** `Race.ingest` приймає аргумент `entries` і через `manage_relationship(:entries, type: :create)` створює записи.
- **Читання для Scoring.** Функція `Pigeon.Club.race_bundle(race_id)` (code interface) повертає plain-структуру; `Scoring` не залежить від Ash-структур.

## Файли
`lib/pigeon/club/{race,entry,arrival,timer_event,timer_reset,clock_check,ring_replacement,raw_event}.ex`, оновлений `club.ex`, `priv/repo/migrations/*`, `priv/resource_snapshots/*`.

## Ризики
- Поведінка `upsert?` з `upsert_fields: []` в AshPostgres — перевірити тестом, що дублікат не повертає помилку.
- `manage_relationship` при upsert `Race` не має дублювати `Entry` → identity на `Entry` + `on_match: :ignore`.
