# 003 — Модель даних

**Пріоритет:** P0 · **Залежить від:** 001 · **Docs:** [ARCH §4](../../ARCH.md)

## Мета
Ash-ресурси, що зберігають факти з подій «як прийшли» з гарантією унікальності на рівні БД.

## Скоуп
**Входить:** ресурси `Race`, `Entry`, `TimerEvent`, `RingReplacement`, `RawEvent`; identities; міграції через `mix ash.codegen`; create-дії.
**Не входить:** HTTP (004), розрахунок (007).

## Вимоги
| Ресурс | Атрибути | Identity |
|---|---|---|
| `Race` | `race_id` (string, PK), `release_at` (utc_datetime_usec), `distances_m` (map loft_id → integer) | `race_id` |
| `Entry` | `race_id`, `ring`, `loft_id` | `race_id + ring` |
| `TimerEvent` | `type` (`arrival` / `power_on` / `clock_check`), `timer_id`, `seq` (integer), `clock`; `race_id`, `ring` (arrival); `true_time` (clock_check) | `timer_id + seq` |
| `RingReplacement` | `old_ring`, `new_ring` | `old_ring + new_ring` |
| `RawEvent` | `idempotency_key`, `type`, `payload` (jsonb), `received_at` | `idempotency_key` |

1. Кожен ресурс має дію `create :ingest`. Ідемпотентність забезпечує `RawEvent` (004): дублікат зупиняється на його унікальному ключі й до типізованих ресурсів не доходить. Identities типізованих ресурсів — друга лінія захисту.
2. `Race :ingest` створює `Race` і `Entry` атомарно (одна транзакція).
3. Усі події таймера — одна таблиця `timer_events`: пара `timer_id + seq` унікальна для будь-якого типу (так у протоколі), а корекції годинника потрібна вся історія таймера за `seq`. Обов'язкові поля за типом — Ash-валідації.
4. Індекси для читання: `timer_events(race_id)`, `timer_events(timer_id, seq)` (унікальний), `entries(race_id, ring)` (унікальний).
5. `Pigeon.Club.Bundle.load/1`: усі дані перегонів plain-мапами (race + entries + усі події таймерів, що мають arrivals цих перегонів + усі ring_replacements).

## Критерії приймання
- [ ] Міграції згенеровані `mix ash.codegen`, застосовуються з нуля.
- [ ] Повторний `create :ingest` з тими самими даними не створює дубліката (помилка унікальності; на рівні API дублікат відсікає `RawEvent`, див. 004).
- [ ] Унікальні індекси існують у БД (не лише в Ash).

## Тести
- По одному тесту на ресурс: створення, дублікат, порушення обов'язкових полів.
- Тест: та сама пара `timer_id + seq` для іншого типу відхиляється.

## Відкриті питання
- `distances_m` для `loft_id`, якого немає в `entries` — зберігаємо як є, ігноруємо при розрахунку.
