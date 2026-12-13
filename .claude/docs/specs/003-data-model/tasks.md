# 003 — Задачі

- [x] 003-01 `RawEvent` + identity + тест дубліката
- [x] 003-02 `Race` + `Entry` + `ingest` з `manage_relationship` + тести (створення, дублікат)
- [x] 003-03 `TimerEvent` (`type`, `timer_id`, `seq`, `clock`, `race_id`, `ring`, `true_time`) + unique identity `timer_id + seq`
- [x] 003-04 Валідації за типом (`arrival` → `race_id`, `ring`; `clock_check` → `true_time`)
- [x] 003-05 Тест: та сама пара `timer_id + seq` для іншого типу → помилка
- [x] 003-06 `RingReplacement` + identity + тест
- [x] 003-07 Індекси для читання (`timer_events.race_id`; `timer_id + seq` — унікальний)
- [x] 003-08 `mix ash.codegen data_model`, міграції застосовуються з нуля
- [x] 003-09 `Pigeon.Club.Bundle.load/1` — збір даних для Scoring + тест
- [x] 003-10 Коміт: «feat: Ash resources for protocol facts»
