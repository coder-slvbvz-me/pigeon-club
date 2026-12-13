# Інструкції для агентів

Застосунок клубу поштових голубів: Elixir + Ash + Phoenix LiveView + PostgreSQL. Що і навіщо — у `README.md`. Деталі — у `.claude/docs/`.

## Перед роботою
1. Прочитай `.claude/docs/IDEA.md` (протокол) і `.claude/docs/ARCH.md`.
2. Знайди свою фічу в `.claude/docs/specs/` і прочитай `spec.md`, потім `plan.md`. Виконуй `tasks.md` згори вниз.
3. Правила Phoenix, LiveView, Ecto та Elixir — у `AGENTS.md` (згенеровано Phoenix). Вони обов'язкові.

## Правила проєкту
- **Протокол — закон.** Назви полів, коди відповідей і формат результатів не змінювати. Якщо протокол мовчить, рішення записується в `.claude/docs/ASSUMPTIONS.md` і покривається тестом.
- **`Pigeon.Scoring*` — чисті функції** над plain-мапами з `Pigeon.Club.Bundle`: без Ash, Repo та IO. Час — `DateTime`, швидкість — `Decimal`, ніякого `float` у розрахунку.
- **UI нічого не рахує.** Дані беруться лише з `Pigeon.Club.race_results/1`.
- **Ідемпотентність** забезпечує `RawEvent`. Нові типи подій мусять мати ключ в `Pigeon.Ingest.idempotency_key/2`.
- Міграції — лише через `mix ash.codegen <name>`.
- Нове правило розрахунку → сценарій у `test/scenarios/*.json`. Якщо правило зачіпає симулятор, онови і `Pigeon.Simulator.Season.expected/3`.
- Після задачі відміть `- [x]` у `tasks.md`. Критерії в `spec.md` відмічає skill `acceptance-check` з доказом.
- Коміти маленькі, по spec; історію не squash-ити.

## Команди
| Дія | Команда |
|---|---|
| Postgres для локальної розробки | `docker run -d --name pigeon-devdb -e POSTGRES_PASSWORD=postgres -p 55432:5432 postgres:16-alpine` |
| Тести локально | `DATABASE_URL=ecto://postgres:postgres@localhost:55432/pigeon_test mix test` |
| Тести в Docker | `docker compose run --rm test` |
| Перед комітом | `mix precommit` (compile --warnings-as-errors, format, test) |
| Лінтер / безпека | `mix credo --strict`, `mix sobelow`, `mix deps.audit` |
| Увесь стек | `docker compose up --build` |
| Звірка з симулятором | `docker compose run --rm test mix pigeon.verify` |
| Шлях рецензента | `scripts/smoke.sh` |

Тести, що пишуть у БД, — `async: false`: однакові ключі в паралельних sandbox-транзакціях дають дедлоки на унікальних індексах, а PubSub спільний для всіх тестів.

## Фінальні перевірки (skills)
Після готовності: `quality-check`, `security-check`, `acceptance-check`, `e2e-qa` у `.claude/skills/`. Звіти — у `.claude/reports/`.
