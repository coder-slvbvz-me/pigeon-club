# 001 — Каркас проєкту

**Пріоритет:** P0 · **Залежить від:** — · **Docs:** [ARCH §2–3](../../../../docs/ARCH.md)

## Мета
Порожній, але робочий Phoenix + Ash застосунок, на який нарощуються решта фіч.

## Скоуп
**Входить:** Mix-проєкт `pigeon`, Phoenix (LiveView), Ash, AshPostgres, AshPhoenix, Repo, `/health`, `.tool-versions`, форматер, Credo (опційно), `Pigeon.Release.migrate/0`.
**Не входить:** ресурси домену, Docker (002).

## Вимоги
1. `mix phx.new pigeon --no-mailer --no-dashboard --no-gettext` (або еквівалент через `igniter`), додані `ash`, `ash_postgres`, `ash_phoenix`, `stream_data` (test).
2. Порожній Ash Domain `Pigeon.Club`, зареєстрований у `config :pigeon, ash_domains`.
3. `GET /health` → `200 {"status":"ok"}`, перевіряє з'єднання з БД (`SELECT 1`).
4. Роутер розділяє API (`/events`, `/races/...`, pipeline `:api`) і UI (`/ui`, pipeline `:browser`). `/` редиректить на `/ui`.
5. `Pigeon.Release.migrate/0` для запуску міграцій із релізу.
6. Версії Elixir/OTP зафіксовані в `.tool-versions`.

## Критерії приймання
- [ ] `mix compile --warnings-as-errors` проходить.
- [ ] `mix test` зелений (включно з тестом на `/health`).
- [ ] `mix format --check-formatted` проходить.
- [ ] `GET /` → редирект на `/ui`.

## Тести
- `HealthControllerTest`: 200 і тіло.

## Відкриті питання
- Конкретні версії Elixir/OTP обираються під доступний multi-arch тег `hexpm/elixir` (див. 002).
