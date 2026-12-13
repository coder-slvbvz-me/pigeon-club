# 003 — Задачі

- [ ] 003-01 `RawEvent` + identity + тест дубліката
- [ ] 003-02 `Race` + `Entry` + `ingest` з `manage_relationship` + тести (створення, дублікат)
- [ ] 003-03 `TimerEvent` (`timer_id`, `seq`, `type`) + unique identity
- [ ] 003-04 `Arrival`, `TimerReset`, `ClockCheck` + `ingest`, що пише й у `TimerEvent`
- [ ] 003-05 Тест: конфлікт `timer_id + seq` між типами → помилка
- [ ] 003-06 `RingReplacement` + identity + тест
- [ ] 003-07 Індекси для читання (`arrivals.race_id`, `entries.race_id`)
- [ ] 003-08 `mix ash.codegen data_model`, перевірити міграції з нуля (`mix ecto.reset`)
- [ ] 003-09 `Club.race_bundle/1` — збір даних для Scoring + тест
- [ ] 003-10 Коміт: «feat: Ash resources for protocol facts»
