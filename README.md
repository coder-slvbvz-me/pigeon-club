# Клуб поштових голубів

Застосунок для сільського клубу любителів поштових голубів. Таймери в голубʼятнях надсилають події (`POST /events`), застосунок рахує результати перегонів (`GET /races/{race_id}/results`) за протоколом і показує їх наживо у вебінтерфейсі. Симулятор таймерів грає сезони з усіма збоями протоколу: вимкненням світла, заміною кілець, повторами і подіями не по порядку.

Стек: Elixir · Ash · Phoenix LiveView · PostgreSQL. Чому саме він — у [ARCH.md](.claude/docs/ARCH.md) §2.

**Коротко про протокол** (повністю — [IDEA.md](.claude/docs/IDEA.md)): клуб оголошує перегони подією `race` (момент випуску `release_at`, заявка `entries` — кільця птахів і їхні голубʼятні, відстані `distances_m`). Таймер голубʼятні нумерує свої події `seq` і шле `arrival` (захід птаха з кільцем), `power_on` (світло вимикали — годинник скинувся) і `clock_check` (суддя звірив годинник зі справжнім часом). Власник повідомляє `ring_replaced`, коли птах отримав нове кільце. Результат — швидкість першого заходу після випуску, м/хв.

**Стан:** зроблено всі 15 specs, зокрема P1/P2. Чого бракує і чому — [TODO.md](.claude/docs/TODO.md): погода (її немає в протоколі), кеш на одному вузлі, правило «перегони тривають 24 години» для статистики птахів. Звіти фінальних перевірок — у [.claude/reports/](.claude/reports).

## Запуск

Потрібен лише Docker (amd64 або arm64 / Apple Silicon).

```bash
docker compose up --build
```

- UI: http://localhost:4000, усе оновлюється наживо:
  - **Перегони** (`/ui/races`) — результати; клік на кільце розкриває, звідки взялася швидкість (усі заходи, поправка годинника, заміна кільця, формула), внизу — аномалії;
  - **Таймери** (`/ui/timers`) — історія кожного таймера: вимкнення світла, звірки годинника, пропуски `seq`, аномалії;
  - **Птахи** (`/ui/birds`) — надійність за сезон і хто губиться найчастіше (заміна кільця не розриває історію);
  - **Журнал** (`/ui/events`) — сирі події з фільтрами й лічильником повторів.
- API: `POST http://localhost:4000/events`, `GET http://localhost:4000/races/{race_id}/results`
- Симулятор стартує сам, коли застосунок готовий. Сезон із 6 перегонів триває ≈ 45 с, далі йдуть нові сезони. Логи: `docker compose logs -f simulator`

Дані зберігаються в томі Postgres: `docker compose down` → `up` нічого не втрачає. Повне очищення — `docker compose down -v`. Застосунок слухає лише `127.0.0.1:4000`.

## Перевірка

| Що | Команда | Успіх |
|---|---|---|
| Усі тести (≈ 210) | `docker compose run --rm test` | `Result: N passed`. Перший запуск збирає окремий тестовий образ (кілька хвилин). Тести пишуть в окрему базу `pigeon_test` того самого контейнера `db`, дані застосунку не чіпають |
| Звірка API з «правдою» симулятора | `docker compose run --rm test mix pigeon.verify` — при запущеному `docker compose up` і після логу симулятора `season 1 finished` (≈ 1 хв після старту) | рядки `ok <race_id>` і `N/N races match.`; до кінця першого сезону команда каже «No expected results … yet» — зачекайте. Звіряються перегони всіх завершених сезонів (`S1-R01`…); власні тестові перегони на кшталт `R1` з прикладу нижче не заважають |
| Увесь шлях рецензента одним скриптом: чистий клон → up → протокол → `down`/`up` → verify → тести | `scripts/smoke.sh` (≈ 2–4 хв) | `OK: everything passed`. Крім Docker потрібні bash, git і curl (Linux/macOS/WSL); скрипт клонує закомічений `HEAD` у тимчасову теку, тож працює лише з git-клоном. Займає порт 4000: спершу `docker compose down` |

Приклад запиту:

```bash
curl -XPOST localhost:4000/events -H 'content-type: application/json' -d '{"type":"race","race_id":"R1","release_at":"2026-06-01T07:00:00Z","entries":[{"ring":"UA-1","loft_id":"L1"}],"distances_m":{"L1":120000}}'
# 202 {"status":"accepted"}   (повтор тієї самої події — 202 {"status":"duplicate"})
curl -XPOST localhost:4000/events -H 'content-type: application/json' -d '{"type":"arrival","timer_id":"T1","seq":1,"race_id":"R1","ring":"UA-1","clock":"2026-06-01T09:00:00Z"}'
# 202 {"status":"accepted"}
curl localhost:4000/races/R1/results
# [{"ring":"UA-1","speed_m_per_min":1000.00}]

curl -XPOST localhost:4000/events -H 'content-type: application/json' -d '{"type":"arrival","timer_id":"T1","seq":2}'
# 422 {"status":"rejected","errors":["clock is required","race_id is required","ring is required"]}
```

## Як це працює

1. **Факти зберігаються як прийшли.** Подія спершу записується в `raw_events` з унікальним ключем ідемпотентності (`timer_id + seq`, `race_id`, `old→new`). Повтор упирається в цей ключ і нічого не змінює (`202 duplicate`). Порядок подій неважливий. Коди відповідей протокол не задає — рішення в [ASSUMPTIONS.md](.claude/docs/ASSUMPTIONS.md) (E1–E7, P1–P4).
2. **Результати рахуються під час читання** чистою функцією `Pigeon.Scoring` (без БД і Ash). Тому подія, що прийшла пізно (`clock_check`, заміна кільця, сама `race`), одразу виправляє результат.
3. **Годинник таймера** (`Scoring.Clock`): події за `seq` діляться на відрізки на кожному `power_on`. До першого вимкнення світла `clock` = справжній час. Далі зсув береться з `clock_check` того самого відрізка, бо годинник іде з правильною швидкістю. Без звірки час невідомий.
4. **Кільця** (`Scoring.Rings`): заміни утворюють граф `new → old`, і кільце із заходу зводиться до кільця з `entries`.
5. **Перший захід після випуску**; швидкість = відстань / хвилини польоту в `Decimal`, округлення half-up до 2 знаків. Птахів без визначеного результату в API немає, а UI показує їх у блоці «Не класифіковано» з причиною.
6. **Симулятор** рахує очікувані відповіді з «правди» (справжній час, справжній птах), а не через `Scoring`. Тому `mix pigeon.verify` — це незалежна перевірка.

## Документація

| Документ | Про що |
|---|---|
| [IDEA.md](.claude/docs/IDEA.md) | Бриф і протокол |
| [ARCH.md](.claude/docs/ARCH.md) | Архітектура, модель даних, алгоритм |
| [INFRA.md](.claude/docs/INFRA.md) | Docker, compose, змінні, скрипти |
| [DESIGN.md](.claude/docs/DESIGN.md) | Принципи UI |
| [DECISIONS.md](.claude/docs/DECISIONS.md) | Ключові рішення і чому |
| [ASSUMPTIONS.md](.claude/docs/ASSUMPTIONS.md) | Що вирішено там, де протокол мовчить |
| [AI.md](.claude/docs/AI.md) | Як працювали з AI-агентами |
| [TODO.md](.claude/docs/TODO.md) | Чого бракує і що можна покращити |
| [specs/](.claude/docs/specs/README.md) | Фічі: `spec.md` (що), `plan.md` (як), `tasks.md` (чекбокси) |
| [AGENTS.md](AGENTS.md) | Інструкції для агентів: правила проєкту, команди, правила Phoenix/Elixir |
| [.claude/skills/](.claude/skills) | Skills фінальних перевірок: якість, безпека, критерії приймання, e2e QA |

## Структура коду

```
lib/pigeon/ingest*          прийом і валідація подій, ідемпотентність, PubSub
lib/pigeon/club/*           Ash-ресурси: Race, Entry, TimerEvent, RingReplacement, RawEvent;
                            Bundle/Timers/Birds завантажують дані для розрахунку;
                            ResultCache — кеш результатів між подіями
lib/pigeon/scoring*         розрахунок: Clock, Rings, Scoring, Timeline, Birds (чисті функції)
lib/pigeon/simulator*       симулятор: Season (генерація), Runner, Client
lib/pigeon_web/             API-контролери і LiveView
lib/mix/tasks/pigeon.verify mix pigeon.verify
test/scenarios/*.json       сценарії протоколу зі збоями та очікуваними результатами
scripts/smoke.sh            наскрізна перевірка на чистому клоні
```
