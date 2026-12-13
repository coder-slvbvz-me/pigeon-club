# 003 — План: модель даних

## Підхід
Один Ash-ресурс на тип факту, `data_layer: AshPostgres.DataLayer`. Ідемпотентність — через identities + `upsert?`. Міграції — лише через `mix ash.codegen <name>`, без ручних правок (крім крайніх випадків).

## Ключові рішення
- **Простір `timer_id + seq`.** Одна таблиця `timer_events` з полем `type` і унікальною identity `timer_id + seq`. *Змінено під час реалізації:* спершу планували три таблиці + окрему `timer_events` для ключа, але одна таблиця дає унікальність без координації між таблицями, а `Clock` і так читає всі події таймера разом. Обов'язкові поля за типом — Ash-валідації з `where: attribute_equals(:type, ...)`.
- **Без upsert.** Дублікати зупиняє `RawEvent` (перша вставка в транзакції). Перша версія події перемагає.
- **`Race` + `Entry` атомарно.** `Race.ingest` приймає аргумент `entries` і через `manage_relationship(:entries, type: :create)` створює записи.
- **Читання для Scoring.** `Pigeon.Club.Bundle.load(race_id)` повертає plain-мапи; `Scoring` не залежить від Ash-структур.

## Файли
`lib/pigeon/club/{race,entry,timer_event,ring_replacement,raw_event,bundle}.ex`, оновлений `club.ex`, `priv/repo/migrations/*`, `priv/resource_snapshots/*`.

## Ризики
- Поява тієї самої пари `timer_id + seq` з іншим вмістом — порушення протоколу; перша подія перемагає (RawEvent), друга вважається дублікатом.
