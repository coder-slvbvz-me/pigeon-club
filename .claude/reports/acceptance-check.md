# Acceptance check — 2026-12-13, коміт 947ab26 (повторно після spec 016)

Підсумок: **P0 10/10 specs (36/36 критеріїв), P1 3/3 (11/11), P2 2/2 (2/2) → 53/53; вимоги брифу 5/5.** Блокерів здачі немає.

Наживо перевірялося в окремому compose-проєкті `pigeon-acc` на хості arm64 (Apple Silicon). Тести: `mix test` → 214 passed (3 properties, 211 tests). Після spec 016 вимоги брифу перевірені повторно: `scripts/smoke.sh` на `HEAD` (чистий клон → up → протокол → `down`/`up` → verify 6/6 → тести) і `mix pigeon.verify` на стеку з чистою базою → `12/12 races match.`

## Вимоги брифу

| ID | Вимога | Статус | Доказ |
|---|---|---|---|
| REQ-1 | Усе піднімається `docker compose up` | ✅ | `up -d --build` → `app running healthy`, `db running healthy`, `simulator running`; симулятор: `season 1 (seed 42): sends: 250, races: 6, duplicates: 19, power_cuts: 7, unchecked_cuts: 2, ring_losses: on_time 10 / late 2 / forgotten 1` |
| REQ-2 | Протокол `POST /events`, `GET /races/{id}/results` | ✅ | race → `202 {"status":"accepted"}`; повтор → `202 {"status":"duplicate"}`; невалідна → `422 {"status":"rejected","errors":[…]}`; `GET` → `[{"ring":"ACC-A","speed_m_per_min":1028.81}]` (123 457 м / 120 хв = 1028,808 → 1028,81); невідомі → 404 |
| REQ-3 | Дані переживають рестарт | ✅ | `down` → `up -d` → той самий результат `ACC-1`; `down -v` → 404 (дані стерто) |
| REQ-4 | amd64 і arm64 | ✅ | хост `arm64`; `docker buildx build --platform linux/amd64,linux/arm64 --target final .` → exit 0, кроки `[linux/amd64 final 6/6]` і `[linux/arm64 final 6/6]` |
| REQ-5 | Лише локально, без хмарних і платних сервісів | ✅ | `git grep 'https?://'` по `docker-compose.yml`, `Dockerfile`, `config`, `scripts`, `lib` — лише посилання в коментарях; образи `postgres:16-alpine`, `hexpm/elixir`, `debian` (публічні); ключів API немає (див. security-check) |

## Specs

| ID | Критерій | Статус | Доказ |
|---|---|---|---|
| 001.1 | compile --warnings-as-errors | ✅ | `mix compile --warnings-as-errors --force` → `Generated pigeon app` |
| 001.2 | mix test зелений з `/health` | ✅ | 211 passed; `health_controller_test.exs` «GET /health reports ok…» |
| 001.3 | format | ✅ | `mix format --check-formatted` → ok |
| 001.4 | `GET /` → `/ui` | ✅ | наживо `302 → /ui/races`; `health_controller_test.exs` «GET / redirects to the UI» |
| 002.1 | `up --build` з чистого клону, `app` healthy, UI відкривається | ✅ | REQ-1; `GET /ui/races` → 200; `scripts/smoke.sh` клонує HEAD |
| 002.2 | `down`/`up` зберігає події | ✅ | REQ-3 |
| 002.3 | `down -v` очищає | ✅ | REQ-3: після `down -v` → 404 |
| 002.4 | `docker compose run --rm test` | ✅ | quality-check: 205 passed у контейнері; smoke-скрипт проганяє тести в контейнері |
| 002.5 | arm64 + buildx для обох платформ | ✅ | REQ-4 |
| 002.6 | Повторна збірка бере кеш залежностей | ✅ | `docker compose build --progress plain app` → `RUN mix deps.get --only prod` **CACHED**, `RUN mix deps.compile` **CACHED** |
| 003.1 | Міграції з `ash.codegen`, застосовуються з нуля | ✅ | `priv/repo/migrations/*` (згенеровані; у `raw_event_journal` дописано backfill); `down -v` → `up` → застосунок healthy |
| 003.2 | Повторний `create :ingest` не дублює | ✅ | `model_test.exs` «timer_id + seq is unique across event types», «a second race with the same race_id…» |
| 003.3 | Унікальні індекси в БД | ✅ | `20261213024340_data_model.exs`: `unique_index` на `raw_events.idempotency_key`, `timer_events(timer_id, seq)`, `ring_replacements(old_ring, new_ring)`, `entries(race_id, ring)`; `model_test.exs` перевіряє відмову БД |
| 004.1 | Кожен тип → 202 | ✅ | `protocol_test.exs` «every event type is accepted with 202» |
| 004.2 | Повтор → `202 duplicate`, один запис | ✅ | `protocol_test.exs` «a repeated event is a 202 duplicate and is stored once»; наживо |
| 004.3 | Невалідні → 422, нічого не записано | ✅ | `protocol_test.exs` «invalid events are rejected with 422 and nothing is stored»; `validate_test.exs` (11 тестів) |
| 004.4 | Паралельно N процесів → один запис, усі 2xx | ✅ | `concurrency_test.exs` |
| 004.5 | LiveView-підписник отримує повідомлення | ✅ | `protocol_test.exs` «subscribers are notified…», «duplicates do not notify» |
| 005.1 | Сценарії годинника | ✅ | `clock_test.exs`: без збоїв; збій із check; без check; два збої; check одразу після `power_on` (seq 1→2) і через години; кілька check (розбіжні) |
| 005.2 | Не залежить від порядку і дублікатів | ✅ | `clock_test.exs` property «order and duplicates of input events…» |
| 006.1 | Пряма заміна, ланцюжок, забута, цикл, розгалуження | ✅ | `rings_test.exs` (9 тестів) |
| 006.2 | Порядок і дублікати `ring_replaced` | ✅ | `rings_test.exs` property; `scoring_test.exs` property |
| 007.1 | Формат точно як у протоколі | ✅ | `results_test.exs` «results follow the protocol format», «speeds are written with exactly two decimals» |
| 007.2 | До випуску, повтори, поза заявкою не впливають | ✅ | `scoring_test.exs` «arrivals before the release and repeated…», «…birds not entered are not ranked», «arrivals for another race…» |
| 007.3 | Збій із check → правильний час; без check → відсутній | ✅ | `scoring_test.exs` «a power cut with a clock check…», «…without a clock check leaves the bird unranked» |
| 007.4 | Заміна кільця (до/після arrival) | ✅ | `scoring_test.exs` «ring replacements map arrivals…»; `test/scenarios/*.json` (пізня заміна) |
| 007.5 | Перестановка й дублювання через API | ✅ | `results_test.exs` «any order with duplicates…»; `scenarios_test.exs` «shuffled with duplicates» (кожен сценарій, кілька seed) |
| 008.1 | За кілька хвилин після `up` в UI є перегони | ✅ | наживо: `season 1 finished` за ≈ 1 хв; `/ui/races` → 200 |
| 008.2 | `mix pigeon.verify` без розбіжностей | ✅ | наживо: `12/12 races match.` (2 сезони) |
| 008.3 | Рестарт симулятора без дублікатів | ✅ | `raw_events`: 513 до рестарту → 513 після; повтори лише лічильником (`sum(duplicate_count)` = 262); `runner_test.exs` «replaying the same season stores nothing new» |
| 008.4 | Кожен тип збою хоча б раз | ✅ | `season_test.exs` «the default season exercises every fault»; лог сезону вище |
| 009.1 | Сценарії зелені в Docker | ✅ | 002.4 |
| 009.2 | `scripts/smoke.sh` на чистому клоні | ✅ | `scripts/smoke.sh` на чистому клоні e65b7c8: `6/6 races match.`, у контейнері `209 passed`, `OK: everything passed in 70s` |
| 009.3 | verify після перших перегонів | ✅ | 008.2 |
| 010.1 | Нова подія без перезавантаження | ✅ | `race_live_test.exs` «results page updates live», «the race list … updates when events arrive» |
| 010.2 | Швидкості = `GET /results` | ✅ | `race_live_test.exs` «results page matches the API…» |
| 010.3 | Невідомий `race_id` → «не знайдено» | ✅ | `race_live_test.exs` «unknown race» |
| 011.1 | Виправлений час: `power_on`, `clock_check`, offset | ✅ | `race_live_test.exs` «corrected clock and replaced ring…» |
| 011.2 | Причина для некласифікованих | ✅ | `race_live_test.exs` «unverified clock: the reason is visible» |
| 012.1 | Сегменти й offset = `Scoring` | ✅ | `timeline_test.exs` «true times agree with the race results»; `timer_live_test.exs` |
| 013.1 | Одна історія після заміни кільця | ✅ | `bird_live_test.exs` «a bird with a replaced ring has one history», «the old ring opens the same history»; `birds_test.exs` |
| 014.1 | Нова подія вгорі без перезавантаження | ✅ | `event_log_live_test.exs` «a new event appears at the top without a reload…» |
| 015.1 | README проходиться без питань | ✅ | окремий агент без контексту пройшов README як рецензент: блокерів немає; 10 зауважень (вимоги `smoke.sh`, як виглядає успіх, глосарій протоколу, шляхи UI, приклади відповідей, посилання на звіти) виправлено в README |
| 015.2 | `scripts/smoke.sh` зелений | ✅ | 009.2 |
| 015.3 | Усі P0 відмічені або в TODO | ✅ | цей звіт: усі 53 критерії відмічено |
| 016.1 | Гріди всюди; 1440 px без горизонтальної прокрутки | ✅ | headless Chrome 1440×900, 8 сторінок (перегони, результати, таймери, таймер, птахи ×2 вкладки, птах, журнал): `scrollWidth − clientWidth = 0` у кожному гріді й на сторінці. Перевірка знайшла 31 px на списку перегонів — виправлено в 947ab26. Сортування, мультисортування, пошук, фільтри, вибір колонок, DnD, ширина — `ui.mjs` 20/20 і `f.mjs` (світла й темна теми) |
| 016.2 | 5 000 рядків плавно, у DOM ≤ ~60 рядків | ✅ | журнал із 5 238 подіями: прокрутка від початку до кінця (338 кадрів) — щонайбільше 28 рядків у DOM, середній кадр 16,6 мс |
| 016.3 | Shift-діапазон; без зсуву при виборі | ✅ | `ui.mjs`: Shift+клік вибирає діапазон, позиції рядків до й після вибору однакові; `jump.mjs`: верх заголовка 312 px після сортування, мультисортування, фільтра й вибору |
| 016.4 | Панель дій; «Excel» дає `.xlsx`, що відкривається | ✅ | `ui.mjs`: панель з'являється, файл скачується; `openpyxl.load_workbook` з `-W error` читає без попереджень: заголовки, числа як числа, закріплений рядок, автофільтр. Перевірка знайшла відсутній стиль Normal — виправлено в 7f5f920. Відкриття вручну в Excel/Numbers не робилося |
| 016.5 | Sidebar тягнеться, згортається з підказками, без миготіння | ✅ | `side.mjs`: 248 → 327 px; після перезавантаження ширина 327 px уже на першому кадрі (`readystatechange: interactive`); згорнутий стан теж; у згорнутому меню підказки «Перегони, Таймери, Птахи, Журнал» |
| 016.6 | Грід = `GET /races/:id/results` | ✅ | `race_live_test.exs` «results page matches the API and explains statuses» (порівнює `data-rows` з API) |
| 016.7 | `?ring=` розгортає; журнал отримує push | ✅ | `race_live_test.exs` «every row carries its breakdown; ?ring= opens it»; `event_log_live_test.exs` «a new event arrives as a pushed row; a retry updates the counter», «a retry of an event beyond the loaded page still reaches the page» |
| 016.8 | Без помилок консолі й CSP | ✅ | `ui.mjs` (обидві теми) і `fit.mjs`: 0 винятків, 0 помилок консолі на всіх сторінках |

## Протокол дослівно (IDEA.md)
- Поля подій і типи (`race`, `arrival`, `power_on`, `clock_check`, `ring_replaced`) — як у брифі (`validate.ex`, `validate_test.exs` «valid events of every type»).
- Відповідь — масив `{"ring", "speed_m_per_min"}`, число з рівно 2 знаками, сортування за спаданням швидкості, рівні — за кільцем (`scoring_test.exs`, `results_test.exs`).
- Коди відповідей протокол не задає: 202/422/400/404/5xx — рішення E1–E7 у `ASSUMPTIONS.md`, кожне з тестом.

## Припущення
Кожне з `ASSUMPTIONS.md` (A, B, E, P) посилається на тест. Під час цієї перевірки A6 (птах із заходами на кількох таймерах) мав лише посилання на код — дописано 2 тести в `scoring_test.exs`.

## Нестабільність
`scripts/smoke.sh` на 7f5f920 один раз упав на кроці «simulator did not finish a season» (180 с очікування). Два наступні прогони того самого коміту — зелені (72–80 с). Логи невдалого прогону не збереглися (скрипт прибирає проєкт). Ймовірна причина — навантаження хоста під час прогону (паралельно працював dev-сервер і headless Chrome); не відтворилося. Записано в `TODO.md`.

## Розбіжності з протоколом / припущеннями
Немає. Відомі обмеження (погода, кеш на одному вузлі, правило 24 год) — у `TODO.md`; вони не є критеріями specs.
