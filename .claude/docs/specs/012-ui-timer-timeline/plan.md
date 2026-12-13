# 012 — План: хронологія таймера

## Підхід
Новий code interface `Club.timer_events(timer_id)` → `Clock.resolve/1` + `Clock.anomalies/1` → рендер. Список таймерів — агрегація по `TimerEvent`.

## Кроки
1. Read-дії: список таймерів з останньою подією й лічильниками; всі події таймера.
2. `TimerIndexLive` (`/ui/timers`), `TimerShowLive` (`/ui/timers/:id`), підписка `timer:<id>`.
3. Візуально сегменти розділені рядком «⚡ power_on — годинник скинуто», offset у заголовку сегмента.
4. Банер «таймер мовчить» — поріг у конфігу (наприклад, 30 хв реального часу).

## Файли
`lib/pigeon/club.ex` (interfaces), `lib/pigeon_web/live/{timer_index_live,timer_show_live}.ex`.

## Як реалізовано
- Розрахунок — чистий `Pigeon.Scoring.Timeline.build/2` поверх того самого `Clock.resolve/1`, що й у результатах (тест «true times agree with the race results»). Завантаження — `Pigeon.Club.Timers` (`list/0`, `get/1`); нових Ash-дій не знадобилось: вистачило `list_timer_events` і `timer_events_for_timers`.
- «Мовчить» рахується від `inserted_at` останньої події; поріг `:timer_silence_s` (30 хв).
- Поправка годинника показується в днях (`+ 9 648 дн 08:00:00`): скинутий годинник стартує з 2000 року.
- Логіку оновлення LiveView винесено в `PigeonWeb.LiveRefresh`.
