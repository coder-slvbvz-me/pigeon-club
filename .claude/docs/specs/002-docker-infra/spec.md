# 002 — Docker та compose

**Пріоритет:** P0 · **Залежить від:** 001 · **Docs:** [INFRA](../../../../docs/INFRA.md)

## Мета
`docker compose up` на чистій машині (amd64 або arm64) піднімає `db`, `app`, `simulator`; дані переживають `down`/`up`.

## Скоуп
**Входить:** `Dockerfile` (multi-stage), `.dockerignore`, `docker-compose.yml` (`db`, `app`, `simulator`, `test` у profile), `rel/start`, healthchecks.
**Не входить:** логіка симулятора (008), CI.

## Вимоги
1. Базові образи лише multi-arch (`hexpm/elixir:*-debian-bookworm-*`, `debian:bookworm-slim`, `postgres:16-alpine`); без `platform:` у compose.
2. Runtime-образ: non-root, містить `curl` для healthcheck.
3. `rel/start` виконує міграції, потім `exec bin/pigeon start`.
4. `db`: named volume `pgdata`, healthcheck `pg_isready`; порт назовні не відкривається.
5. `app`: порт `4000`, `depends_on db: service_healthy`, healthcheck на `/health`.
6. `simulator`: той самий образ `pigeon-club:local`, `depends_on app: service_healthy`, `restart: unless-stopped`.
7. `test`: `target: build`, `MIX_ENV=test`, БД `pigeon_test`, `profiles: [test]`.
8. Жодних зовнішніх ключів, `.env` не потрібен; `SECRET_KEY_BASE` — фіксоване несекретне значення в compose.

## Критерії приймання
- [ ] `docker compose up --build` з чистого клону → `app` healthy, http://localhost:4000/ui відкривається.
- [ ] Після `down` і `up` раніше прийняті події на місці.
- [ ] `docker compose down -v` повністю очищає дані.
- [ ] `docker compose run --rm test` проганяє `mix test`.
- [ ] Збирається на arm64 (Apple Silicon); `docker buildx build --platform linux/amd64,linux/arm64 .` завершується успішно.
- [ ] Повторна збірка без змін коду використовує кеш шару залежностей.

## Тести
- Покривається `scripts/smoke.sh` (009).

## Відкриті питання
- Якщо `esbuild`/`tailwind` не мають бінарника під одну з архітектур — фіксуємо версії, де є обидва.
