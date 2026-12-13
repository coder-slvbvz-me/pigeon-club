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
