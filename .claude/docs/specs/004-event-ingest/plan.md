# 004 — План: прийом подій

## Підхід
Тонкий контролер → `Pigeon.Ingest.ingest(map)` → `{:ok, :accepted | :duplicate} | {:error, errors}`. Вся логіка протоколу в `Ingest`, контролер лише мапить результат на HTTP.

## Потік
```
EventController.create
  └─ Ingest.ingest(params)
       ├─ Ingest.Validate.validate(params)       # типи, обов'язкові поля, ISO 8601 Z
       ├─ idempotency_key(params)
       ├─ Repo.transaction:
       │    ├─ RawEvent upsert → inserted? чи вже був
       │    └─ якщо новий → <Resource>.ingest(params)
       └─ після коміту: Ingest.Notify.broadcast(params)
```

- **Як визначити дублікат.** `RawEvent` — перша вставка в транзакції. Ash сам відкочує транзакцію при помилці будь-якої дії, тому після відкату перевіряємо: якщо `RawEvent` з цим ключем уже є — це дублікат (unique violation чекає на конкурентну транзакцію, тож ключ на цей момент уже закомічений). Інакше помилка класу invalid → 422, решта → 5xx.
- **Та сама пара `timer_id + seq` з іншим вмістом** — той самий ключ, тож вважається дублікатом: перша версія перемагає.
- **Валідація.** Окремий модуль з чистими функціями (простіше тестувати, ніж Ash-валідації на кожному ресурсі); Ash-ресурси мають власні `allow_nil? false` як другу лінію.
- **Парсинг часу.** `DateTime.from_iso8601/1`, вимагаємо offset 0.
- **Конкурентність.** Гарантується unique index у БД; при `unique_violation` на гонці — повторна перевірка → `:duplicate`.

## Файли
`lib/pigeon/ingest.ex`, `lib/pigeon/ingest/{validate,notify}.ex`, `lib/pigeon_web/controllers/event_controller.ex`, `test/pigeon_web/protocol_test.exs`, `test/pigeon/ingest/validate_test.exs`.

## Ризики
- Phoenix `Plug.Parsers` для невалідного JSON кидає `Plug.Parsers.ParseError` → 400 через `FallbackController`/`ErrorJSON`.
