# 011 — План: розбір результату

## Підхід
Розширити `Scoring.Result` деталями по кожному учаснику (усі заходи з причиною, використані check-и, ланцюжок кілець). UI тільки рендерить.

## Кроки
1. `Scoring` повертає `details[ring] = %{arrivals: [%{seq, timer_id, clock, true_time, status, counted?, reason}], ring_chain: [...], clock_corrections: [...]}`.
2. Розкривний рядок у `RaceShowLive` (`phx-click` toggle, стан у assigns) — без окремого маршруту.
3. Формула швидкості: `152 300 м ÷ (8 045 с ÷ 60) = 1 135,86 м/хв`.

## Файли
`lib/pigeon/scoring.ex` (details), `lib/pigeon_web/live/race_show_live.ex`, `lib/pigeon_web/components/result_breakdown.ex`.
