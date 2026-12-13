# 005 — План: корекція годинника

## Підхід
Чиста функція над списком структур. Без процесів, без БД. TDD: спочатку таблиця сценаріїв із очікуваним результатом, потім реалізація.

## Алгоритм
```
events
|> Enum.uniq_by(& &1.seq)
|> Enum.sort_by(& &1.seq)
|> chunk на сегменти: новий сегмент починається з кожного power_on
|> для кожного сегмента:
     segment 0 → offset = 0, status :exact
     checks = clock_check-и сегмента за seq
     checks == [] → offset nil, status :unverified
     інакше offset = diff(hd(checks).true_time, hd(checks).clock), status :corrected
     різні offset (> 1 с) → anomaly :inconsistent_checks
|> map seq → %{true_time: clock + offset | nil, status, segment}
```
Аномалії: `:gap_in_seq`, `:inconsistent_checks`, `:unverified_segment`, `:check_mismatch_in_segment_0`.

## Структури
`%Clock.Event{type, seq, clock, true_time}` (true_time лише для check). Конвертація з Ash-записів — в адаптері 007, не тут.

## Файли
`lib/pigeon/scoring/clock.ex`, `test/pigeon/scoring/clock_test.exs`, `test/support/generators.ex` (StreamData).
