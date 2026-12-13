# 004 — Задачі

- [ ] 004-01 `Ingest.Validate` для кожного типу + юніт-тести (валідні/невалідні)
- [ ] 004-02 `idempotency_key/1` + тести
- [ ] 004-03 `Ingest.ingest/1` з транзакцією і визначенням дубліката
- [ ] 004-04 `EventController` + маршрут `POST /events`, коди 202/400/422
- [ ] 004-05 `Ingest.Notify` — PubSub-топіки `events`, `races`, `race:<id>`, `timer:<id>`
- [ ] 004-06 ConnTest: кожен тип, дублікат, невалідні, невідомий type, не-JSON
- [ ] 004-07 Тест конкурентності (N паралельних однакових запитів → 1 запис)
- [ ] 004-08 Тест: `arrival` до `race` приймається
- [ ] 004-09 Коміт: «feat: POST /events with idempotent ingest»
