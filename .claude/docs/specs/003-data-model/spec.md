# 003 — Модель даних

**Пріоритет:** P0 · **Залежить від:** 001 · **Docs:** [ARCH §4](../../../../docs/ARCH.md)

## Мета
Ash-ресурси, що зберігають факти з подій «як прийшли» з гарантією унікальності на рівні БД.

## Скоуп
**Входить:** ресурси `Race`, `Entry`, `Arrival`, `TimerReset`, `ClockCheck`, `RingReplacement`, `RawEvent`; identities; міграції через `mix ash.codegen`; create-дії з upsert.
**Не входить:** HTTP (004), розрахунок (007).

## Вимоги
| Ресурс | Атрибути | Identity |
|---|---|---|
| `Race` | `race_id` (string, PK), `release_at` (utc_datetime_usec), `distances_m` (map loft_id → integer) | `race_id` |
| `Entry` | `race_id`, `ring`, `loft_id` | `race_id + ring` |
| `Arrival` | `timer_id`, `seq` (integer), `race_id`, `ring`, `clock` | `timer_id + seq` |
| `TimerReset` | `timer_id`, `seq`, `clock` | `timer_id + seq` |
| `ClockCheck` | `timer_id`, `seq`, `clock`, `true_time` | `timer_id + seq` |
| `RingReplacement` | `old_ring`, `new_ring` | `old_ring + new_ring` |
| `RawEvent` | `idempotency_key`, `type`, `payload` (jsonb), `received_at` | `idempotency_key` |

1. Кожен ресурс має дію `create :ingest` з `upsert? true`, `upsert_identity` і `upsert_fields []` (перша версія перемагає, дублікат — no-op без помилки).
2. `Race :ingest` створює `Race` і `Entry` атомарно (одна транзакція).
3. Унікальність `timer_id + seq` між `Arrival`/`TimerReset`/`ClockCheck`: окрема таблиця `timer_events(timer_id, seq, type)` з унікальним індексом або еквівалент; конфлікт різних типів на одній парі → помилка валідації.
4. Індекси для читання: `arrivals(race_id)`, `arrivals(timer_id, seq)`, `entries(race_id)`.
5. Дії читання для `Scoring`: усі дані перегонів одним викликом (race + entries + arrivals за race_id + усі timer-події таймерів, що мають arrivals цих перегонів + усі ring_replacements).

## Критерії приймання
- [ ] Міграції згенеровані `mix ash.codegen`, застосовуються з нуля.
- [ ] Повторний `create :ingest` з тими самими даними не створює дубліката й не повертає помилку.
- [ ] Унікальні індекси існують у БД (не лише в Ash).

## Тести
- По одному тесту на ресурс: створення, дублікат, порушення обов'язкових полів.
- Тест на конфлікт `timer_id + seq` між різними типами.

## Відкриті питання
- `distances_m` для `loft_id`, якого немає в `entries` — зберігаємо як є, ігноруємо при розрахунку.
