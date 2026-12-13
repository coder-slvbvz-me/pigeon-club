# 009 — Сценарії та скрипти перевірки

**Пріоритет:** P0 · **Залежить від:** 007, 008 · **Docs:** [INFRA §6](../../../../docs/INFRA.md)

## Мета
Рецензент однією командою переконується, що все запускається і результати правильні.

## Скоуп
**Входить:** `test/scenarios/*.json`, тест-ранер сценаріїв, `mix pigeon.verify`, `scripts/smoke.sh`.

## Вимоги
1. Формат сценарію: `{"name", "description", "events": [...], "expected": {"<race_id>": [...]}}`.
2. Сценарії (мінімум): `basic`, `duplicates`, `out_of_order`, `burst_after_silence`, `power_loss_with_check`, `power_loss_without_check`, `ring_replaced_before`, `ring_replaced_after`, `ring_replaced_forgotten`, `arrival_before_release`, `repeat_arrivals`, `not_entered_bird`, `combined_chaos`.
3. ExUnit-ранер проганяє кожен сценарій через `POST /events` і порівнює `GET /results` з `expected`; також — у перемішаному порядку з дублікатами.
4. `mix pigeon.verify [--url URL] [--dir DIR]`: порівнює expected симулятора з API, друкує розбіжності, код виходу ≠ 0 при помилці.
5. `scripts/smoke.sh` за INFRA §6: clone → up → health → POST/GET → down/up (persistence) → test → down -v.

## Критерії приймання
- [ ] Усі сценарії зелені в `docker compose run --rm test`.
- [ ] `scripts/smoke.sh` проходить на чистому клоні.
- [ ] `docker compose run --rm test mix pigeon.verify` проходить, коли симулятор відпрацював хоча б одні перегони.

## Тести
- Самі сценарії — тести; `smoke.sh` — ручний/CI запуск.
