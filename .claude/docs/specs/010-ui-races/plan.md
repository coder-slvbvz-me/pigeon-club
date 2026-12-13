# 010 — План: UI перегонів

## Підхід
Два LiveView, функціональні компоненти для таблиці, статусу та форматування. Дані — з `Race.results` (повний розбір `Scoring.Result`).

## Компоненти
- `PigeonWeb.Format` — `speed/1`, `distance/1`, `duration/1`, `local_time/1` (Europe/Kyiv через `tz` або `tzdata`), `utc_title/1`.
- `PigeonWeb.Components.StatusBadge` — мітка + клас кольору за DESIGN §4.
- `RaceIndexLive` — `mount` підписується на `races`, `handle_info` → `send_update`/re-assign з debounce через `Process.send_after`.
- `RaceShowLive` — підписка на `race:<id>` і `races`; таблиця класифікованих + блок «Не класифіковано».
- Позначка «оновлено о …».

## Залежності
- Часова зона: `tz` (легкий, без автооновлення бази) або `tzdata`. Обрати `tz`.

## Стилі
Tailwind, що ставить Phoenix, — мінімальний набір класів; без daisyUI/компонентних бібліотек понад згенероване.

## Файли
`lib/pigeon_web/live/{race_index_live,race_show_live}.ex`, `lib/pigeon_web/format.ex`, `lib/pigeon_web/components/status_badge.ex`, тести в `test/pigeon_web/live/`.
