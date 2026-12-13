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
            ├─ position кожного заходу: :before / :after / :unknown відносно release_at
            ├─ group by entry_ring → перший захід після випуску (за seq у межах таймера)
            ├─ speed у Decimal, round(2, :half_up)
            └─ sort speed desc, ring asc
```

## Уточнення під час реалізації: непідтверджений час
У межах таймера `seq` іде за справжнім часом. Тому захід у сегменті без `clock_check`:
- **точно до випуску**, якщо в того ж таймера є подія з більшим `seq` і відомим часом ≤ `release_at`;
- **точно після**, якщо є подія з меншим `seq` і відомим часом > `release_at`;
- інакше — невідомо.

Для птаха йдемо його заходами за `seq` і пропускаємо ті, що точно до випуску. Перший із решти зараховується, якщо його час відомий. Якщо ні — птах `:unverified_clock`. Це суворіше й точніше, ніж «просто ігнорувати непідтверджені заходи»: інакше пізніший повторний захід з відомим часом помилково став би «першим». Відомий час дає і сам `clock_check` (`true_time`).

Якщо в птаха заходи на кількох таймерах (протокол не пов'язує таймер із голубʼятнею), кандидат шукається в кожному таймері; невизначеність у будь-якому → `:unverified_clock`.

## Вихідна структура
```elixir
%Scoring.Result{
  ranked: [%{place, ring, loft_id, distance_m, arrival, flight_us, speed, arrivals}],
  unranked: [%{ring, loft_id, reason, arrivals}],   # :no_arrival | :unverified_clock | :no_distance
  not_entered: [arrival],                           # кільце не зводиться до заявки (у т.ч. :ring_conflict)
  anomalies: [...]
}
```

## Серіалізація
API пише швидкість як JSON-число рівно з двома знаками, прямо з `Decimal` (`Jason.Fragment`): `1000.00`, `1234.50`. *Виявлено smoke-тестом:* `Decimal.to_float/1` + Jason дає `1.0e3` — валідне число, але ламає наївні текстові порівняння. `to_protocol/1` (float) лишився для тестів і порівнянь за значенням.

## Файли
`lib/pigeon/scoring.ex`, `lib/pigeon/club/race.ex` (action `:results`), `lib/pigeon_web/controllers/result_controller.ex`, `test/pigeon/scoring_test.exs`, `test/pigeon_web/results_test.exs`.

## Ризики
- Неочевидне округлення float → тільки `Decimal` до серіалізації.
- Великі перегони: усі timer-події таймерів, що брали участь, — обсяг малий для клубу, ок.
