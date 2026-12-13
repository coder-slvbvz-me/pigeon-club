# Клуб поштових голубів

Застосунок для сільського клубу любителів поштових голубів. Таймери в голубʼятнях надсилають події (`POST /events`), застосунок рахує результати перегонів (`GET /races/{race_id}/results`) за протоколом і показує їх наживо у вебінтерфейсі. Симулятор таймерів грає сезони з усіма збоями протоколу: вимкненням світла, заміною кілець, повторами і подіями не по порядку.

Стек: Elixir · Ash · Phoenix LiveView · PostgreSQL. Чому саме він — у [ARCH.md](.claude/docs/ARCH.md) §2.

## Запуск

Потрібен лише Docker (amd64 або arm64 / Apple Silicon).

```bash
docker compose up --build
```

- UI: http://localhost:4000, усе оновлюється наживо:
  - **Перегони** — результати; клік на кільце розкриває, звідки взялася швидкість (усі заходи, поправка годинника, заміна кільця, формула);
  - **Таймери** — історія кожного таймера: вимкнення світла, звірки годинника, пропуски `seq`, аномалії;
  - **Птахи** — надійність за сезон і хто губиться найчастіше (заміна кільця не розриває історію);
  - **Журнал** — сирі події з фільтрами й лічильником повторів.
- API: `POST http://localhost:4000/events`, `GET http://localhost:4000/races/{race_id}/results`
- Симулятор стартує сам, коли застосунок готовий. Сезон із 6 перегонів триває ≈ 45 с, далі йдуть нові сезони. Логи: `docker compose logs -f simulator`

Дані зберігаються в томі Postgres: `docker compose down` → `up` нічого не втрачає. Повне очищення — `docker compose down -v`.

## Перевірка

| Що | Команда |
|---|---|
| Усі тести (≈ 190, у контейнері) | `docker compose run --rm test` |
| Звірка результатів API з «правдою» симулятора | `docker compose run --rm test mix pigeon.verify` (після логу `season 1 finished`) |
| Шлях рецензента: чистий клон → up → протокол → `down`/`up` → verify → тести | `scripts/smoke.sh` (потрібні bash, git, curl, вільний порт 4000) |

Приклад запиту:

```bash
curl -XPOST localhost:4000/events -H 'content-type: application/json' -d '{"type":"race","race_id":"R1","release_at":"2026-06-01T07:00:00Z","entries":[{"ring":"UA-1","loft_id":"L1"}],"distances_m":{"L1":120000}}'
curl -XPOST localhost:4000/events -H 'content-type: application/json' -d '{"type":"arrival","timer_id":"T1","seq":1,"race_id":"R1","ring":"UA-1","clock":"2026-06-01T09:00:00Z"}'
curl localhost:4000/races/R1/results
# [{"ring":"UA-1","speed_m_per_min":1000.00}]
```

## Як це працює

1. **Факти зберігаються як прийшли.** Подія спершу записується в `raw_events` з унікальним ключем ідемпотентності (`timer_id + seq`, `race_id`, `old→new`). Повтор упирається в цей ключ і нічого не змінює (`202 duplicate`). Порядок подій неважливий.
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
| [TODO.md](.claude/docs/TODO.md) | Чого не зроблено |
| [specs/](.claude/docs/specs/README.md) | Фічі: `spec.md` (що), `plan.md` (як), `tasks.md` (чекбокси) |
| [AGENTS.md](AGENTS.md) | Інструкції для агентів: правила проєкту, команди, правила Phoenix/Elixir |
| [.claude/skills/](.claude/skills) | Skills фінальних перевірок: якість, безпека, критерії приймання, e2e QA |

## Структура коду

```
lib/pigeon/ingest*          прийом і валідація подій, ідемпотентність, PubSub
lib/pigeon/club/*           Ash-ресурси: Race, Entry, TimerEvent, RingReplacement, RawEvent;
                            Bundle/Timers/Birds завантажують дані для розрахунку
lib/pigeon/scoring*         розрахунок: Clock, Rings, Scoring, Timeline, Birds (чисті функції)
lib/pigeon/simulator*       симулятор: Season (генерація), Runner, Client
lib/pigeon_web/             API-контролери і LiveView
lib/mix/tasks/pigeon.verify mix pigeon.verify
test/scenarios/*.json       сценарії протоколу зі збоями та очікуваними результатами
scripts/smoke.sh            наскрізна перевірка на чистому клоні
```
