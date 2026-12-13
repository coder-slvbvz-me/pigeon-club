---
name: quality-check
description: Final code quality and test coverage check of the pigeon club app (Elixir/Ash/Phoenix). Use when the app is complete, before hand-off, or when asked to check code quality, linting, warnings, formatting, dead code or test coverage. Produces a report in .claude/reports/.
---

# Перевірка якості коду і покриття тестами

Запускається, коли застосунок готовий (усі P0 specs виконано). Мета — знайти й виправити проблеми якості до здачі, а не переписати код.

## Контекст
- Стек і структура: `.claude/docs/ARCH.md` §3.
- Найважливіший код: `lib/pigeon/scoring*` (розрахунок результатів), `lib/pigeon/ingest*` (прийом подій), `lib/pigeon/simulator*`.
- Правила для агентів: `AGENTS.md`.

## Кроки

1. **Компіляція без попереджень**
   `mix compile --warnings-as-errors --force`
2. **Форматування**
   `mix format --check-formatted`
3. **Лінтер**
   `mix credo --strict`. Виправляти: проблеми рівня design/readability/refactor у `lib/`. Не чіпати згенерований Phoenix-код (`core_components.ex`, `layouts.ex`), якщо зауваження косметичне.
4. **Невикористані залежності**
   `mix deps.unlock --check-unused`
5. **Тести й покриття**
   `mix test --cover --warnings-as-errors`
   - Поріг у `mix.exs` (`test_coverage: [summary: [threshold: ...]]`).
   - Окремо перевірити покриття модулів `Pigeon.Scoring*` і `Pigeon.Ingest*`: **≥ 90 %**. Для решти `lib/pigeon` — ≥ 80 %. Згенерований web-код не рахуємо.
   - Нестабільні тести: прогнати `mix test` 3 рази з різним `--seed`. Будь-яке падіння — це баг, а не «флейк».
6. **Тести в Docker** (так запускатиме рецензент)
   `docker compose run --rm test`
7. **Ручний огляд** (читати код, не лише інструменти):
   - `Scoring` — чисті функції, без IO і Ash; час рахується в `Decimal`/цілих, а не `float`;
   - немає дублювання логіки протоколу між `Scoring`, UI і симулятором (UI бере результати лише з `Scoring`);
   - кожна property-перевірка порядку/дублікатів справді перемішує і дублює події;
   - тести перевіряють поведінку, а не реалізацію; немає `Process.sleep` для синхронізації;
   - модулі й публічні функції мають `@moduledoc`/`@doc` там, де поведінка неочевидна;
   - немає закоментованого коду, TODO без посилання на `.claude/docs/TODO.md`.

## Що робити зі знахідками
- Просте і безпечне (форматування, попередження, очевидний dead code) — виправити одразу, окремим комітом `chore(quality): ...`.
- Недостатнє покриття критичного модуля — дописати тести.
- Те, що потребує редизайну, — не виправляти, а записати в звіт і `.claude/docs/TODO.md`.
- Після виправлень повторити кроки 1–6.

## Звіт
Записати `.claude/reports/quality-check.md`:

```
# Quality check — <дата>, коміт <sha>
| Перевірка | Результат |
|---|---|
| compile --warnings-as-errors | ✅ / ❌ |
| format | ... |
| credo --strict | N зауважень (виправлено M) |
| тести | N passed, 0 failed, 3 прогони |
| покриття загальне / Scoring / Ingest | xx % / xx % / xx % |
| docker compose run --rm test | ... |
## Знахідки
- [виправлено|TODO] файл:рядок — опис
```
Закомітити звіт.
