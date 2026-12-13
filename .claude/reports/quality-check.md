# Quality check — 2026-12-13, коміт 385e7f5

| Перевірка | Результат |
|---|---|
| `mix compile --warnings-as-errors --force` | ✅ без попереджень |
| `mix format --check-formatted` | ✅ |
| `mix credo --strict` | 21 зауваження → 1 (виправлено 20; лишилось косметичне в згенерованому `core_components.ex`) |
| `mix deps.unlock --check-unused` | ✅ невикористаних залежностей немає |
| Тести локально | 205 passed (3 properties, 202 tests), 0 failed, 3 прогони з різним `--seed` |
| Покриття загальне | **95,1 %** (поріг у `mix.exs` — 80 %) |
| Покриття `Scoring*` (≥ 90 %) | Scoring 100 %, Clock 95,7 %, Rings 95,6 %, Birds 94,7 %, Timeline 100 % ✅ |
| Покриття `Ingest*` (≥ 90 %) | Ingest 93,9 %, Validate 90,6 %, Notify 100 % ✅ |
| Решта `lib/pigeon` (≥ 80 %) | ✅ Simulator 90,5 %, Runner 96,2 %, Season 99,5 %, Client 100 %, `mix pigeon.verify` 94,7 %. Нижче порогу лише згенерований код: `Pigeon.Club` 50 % (макроси code interface Ash), `Pigeon.Application` 66,7 %, `Pigeon.Repo` 80 % |
| `docker compose run --rm test` | ✅ 205 passed |

## Знахідки
- [виправлено] `lib/pigeon/simulator/season.ex` — 6 функцій із надто глибокою вкладеністю / складністю (`race_round`, `lose_rings`, `observe_timers`, `schedule`, `expected`). Винесено в окремі функції без зміни порядку викликів генератора випадкових чисел: хеші сезонів для seed 42, 7, 2026, 1 до і після однакові.
- [виправлено] `lib/pigeon/ingest.ex:29` — вкладеність 3: запис винесено в `store/4`, обробку невдалого запису — в `not_written/5`.
- [виправлено] `lib/pigeon/ingest/validate.ex:168` — складність 11: перевірки `entries` винесено в `parse_entries/1` з guard-клаузами.
- [виправлено] `lib/pigeon/simulator/runner.ex:37` — невикористаний результат `Enum.reduce`.
- [виправлено] аліаси вкладених модулів (`race.ex`, `health_controller.ex`, `protocol_test.exs`, `data_case.ex`), порядок аліасів у двох LiveView.
- [виправлено] `@moduledoc` для `HealthController`.
- [виправлено] 0 % покриття `mix pigeon.verify` і `Pigeon.Simulator`: новий наскрізний тест `test/pigeon/simulator/end_to_end_test.exs` — застосунок на випадковому порту, симулятор грає сезон по HTTP, `mix pigeon.verify` дає 6/6; шляхи помилок verify; очікування `/health`; конфіг із змінних середовища.
- [виправлено] похідні `Inspect.*` (Ash/Ecto) виключено з підрахунку покриття.
- [лишено] `lib/pigeon_web/components/core_components.ex:210` — косметичний аліас у згенерованому Phoenix-коді (правило skill: не чіпати).

## Ручний огляд
- `Pigeon.Scoring*` — чисті функції: без Ash, Repo, IO, Logger. Час — `DateTime`/цілі мікросекунди, швидкість — `Decimal`; `float` лише у видачі протоколу (`to_protocol/1`) і при прийомі дробової відстані з JSON (`Decimal.from_float/1`).
- UI не рахує: LiveView беруть дані з `Pigeon.Club.race_results/1` і завантажувачів `Club.Timers` / `Club.Birds`, які викликають чисті `Scoring.Timeline` / `Scoring.Birds`. Симулятор рахує очікування з «правди», незалежно від `Scoring`.
- Property-тести (`Clock`, `Rings`, `Scoring`, сценарії через HTTP) справді перемішують і дублюють події (`shuffle_dup/2`).
- `Process.sleep` у тестах немає; TODO/FIXME в коді немає; закоментований код лише в згенерованих файлах Phoenix (`core_components.ex`, `error_json.ex`).
