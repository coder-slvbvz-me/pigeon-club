# 007 — План: результати перегонів

## Підхід
`Scoring.results(bundle)` — чиста функція, повертає повний розбір (класифіковані + некласифіковані з причинами). API віддає лише класифікованих у протокольному форматі; UI (010/011) використовує повний розбір.

## Потік
```
GET /races/:id/results
  └─ Race.results(race_id)               # Ash generic action
       ├─ Club.race_bundle(race_id)      # 003
       └─ Scoring.results(bundle)
            ├─ Clock.resolve по кожному timer_id   # 005
            ├─ Rings.build(replacements)           # 006
            ├─ для кожного arrival: true_time, status, entry_ring
            ├─ group by entry_ring → перший валідний після release_at
            ├─ speed у Decimal, round(2, :half_up)
            └─ sort speed desc, ring asc
```

## Вихідна структура
```elixir
%Scoring.Result{
  classified: [%{ring, loft_id, distance_m, arrival_true_time, flight_seconds, speed}],
  unclassified: [%{ring, reason}],   # :no_arrival | :unverified_clock | :no_distance | :ring_conflict
  anomalies: [...]
}
```

## Серіалізація
`speed` → `Decimal.to_float/1` у JSON (2 знаки гарантує round). Перевірити, що `1234.5` не стане `1234.50` проблемою — у JSON число, порівнюємо як число.

## Файли
`lib/pigeon/scoring.ex`, `lib/pigeon/club/race.ex` (action `:results`), `lib/pigeon_web/controllers/result_controller.ex`, `test/pigeon/scoring_test.exs`, `test/pigeon_web/results_test.exs`.

## Ризики
- Неочевидне округлення float → тільки `Decimal` до серіалізації.
- Великі перегони: усі timer-події таймерів, що брали участь, — обсяг малий для клубу, ок.
