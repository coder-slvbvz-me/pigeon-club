# Інфраструктура

> Контекст: [IDEA.md](IDEA.md) (вимоги), [ARCH.md](ARCH.md) (архітектура).
> Мета: рецензент з **чистою машиною і лише Docker** за кілька хвилин запускає застосунок, симулятор і тести.

## 1. Вимоги → рішення

| # | Вимога | Як виконуємо | Як перевірити |
|---|---|---|---|
| 1 | `docker compose up` піднімає застосунок, БД окремим сервісом і симулятор | 3 сервіси: `db`, `app`, `simulator`; порядок старту через `depends_on: condition: service_healthy` | `docker compose up`, відкрити http://localhost:4000/ui |
| 2 | Застосунок і симулятор говорять одним протоколом | Симулятор шле `POST /events` по HTTP у мережі compose (`http://app:4000`) | Логи `simulator`, сторінка перегонів оновлюється |
| 3 | Дані переживають `down` + `up` | Named volume `pgdata` для `/var/lib/postgresql/data` | `scripts/smoke.sh` (крок persistence) |
| 4 | amd64 і arm64 | Тільки multi-arch базові образи, збірка локально → нативна архітектура хоста, без `platform:` | Запуск на Apple Silicon і x86; `docker buildx build --platform linux/amd64,linux/arm64 .` |
| 5 | Локально, безкоштовно, без ключів | Офіційні публічні образи; жодних хмарних SDK; `SECRET_KEY_BASE` — фіксоване несекретне значення для локального запуску | `grep` по репо: немає зовнішніх URL/ключів у конфігах |

## 2. Сервіси

```yaml
# docker-compose.yml (скорочено)
services:
  db:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: pigeon
      POSTGRES_PASSWORD: pigeon
      POSTGRES_DB: pigeon
    volumes:
      - pgdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U pigeon -d pigeon"]
      interval: 2s
      retries: 30

  app:
    build: .
    image: pigeon-club:local
    command: ["/app/bin/start"]          # міграції + старт релізу
    environment:
      DATABASE_URL: ecto://pigeon:pigeon@db/pigeon
      SECRET_KEY_BASE: local-dev-only-not-a-secret-...   # ≥ 64 символи
      PHX_HOST: localhost
      PORT: "4000"
    ports: ["127.0.0.1:4000:4000"]   # лише ця машина: логіну немає
    depends_on:
      db: { condition: service_healthy }
    healthcheck:
      test: ["CMD", "curl", "-fsS", "http://localhost:4000/health"]
      interval: 2s
      retries: 60
    restart: unless-stopped

  simulator:
    image: pigeon-club:local             # той самий образ, без повторної збірки
    command: ["/app/bin/pigeon", "eval", "Pigeon.Simulator.run()"]
    environment:
      APP_URL: http://app:4000
      PIGEON_ROLE: simulator             # release без налаштувань БД/endpoint
      SIM_SEED: "42"
      SIM_SPEED: "600"                   # 10 хв симуляції = 1 с; паузи > 2 хв пропускаються
      SIM_EXPECTED_DIR: /expected
    volumes:
      - expected:/expected               # «правильні відповіді» для verify
    depends_on:
      app: { condition: service_healthy }
    restart: unless-stopped

  test:
    build: { context: ., target: build }
    profiles: ["test"]                   # не стартує з `docker compose up`
    command: ["mix", "test"]
    environment:
      MIX_ENV: test
      DATABASE_URL: ecto://pigeon:pigeon@db/pigeon_test
    depends_on:
      db: { condition: service_healthy }

volumes:
  pgdata:
  expected:                              # спільний для simulator і test
```

Примітки:
- `app` публікує лише порт `4000`. Порт Postgres назовні не відкриваємо, щоб не конфліктувати з локальним Postgres рецензента.
- Тестова БД `pigeon_test` живе в тому ж контейнері `db` і створюється `mix test` (alias `ecto.create`); робочі дані вона не чіпає.
- `config/prod.exs` без `force_ssl`: застосунок працює лише локально по HTTP, а симулятор звертається до нього як `http://app:4000`.
- Очікувані результати лежать в іменованому томі `expected`, спільному для `simulator` і `test`. Bind mount `./tmp/expected` відкинули: на Linux він створюється від root, а реліз працює від `nobody`.
- Симулятор детермінований за `SIM_SEED`. Після рестарту він заново надсилає ті самі події — дублікати відсікає ідемпотентність, отже рестарт сам собою перевіряє, що вона працює.

## 3. Dockerfile

Багатоетапний, один образ для `app` і `simulator`:

```dockerfile
ARG ELIXIR_IMAGE=hexpm/elixir:<elixir>-erlang-<otp>-debian-bookworm-<date>-slim
ARG RUNTIME_IMAGE=debian:bookworm-slim

FROM ${ELIXIR_IMAGE} AS build
# build-essential, git; mix local.hex/rebar; deps.get → deps.compile
# (окремі шари для кешу: спочатку mix.exs/mix.lock, потім код)
# assets.deploy (esbuild/tailwind — бінарники під обидві архітектури)
# MIX_ENV=prod mix release

FROM ${RUNTIME_IMAGE} AS runtime
# libstdc++6 openssl libncurses6 locales ca-certificates curl
# non-root користувач, WORKDIR /app
# COPY --from=build _build/prod/rel/pigeon ./
# COPY rel/start /app/bin/start
```

- Точні версії Elixir/OTP і тег `hexpm/elixir` фіксуються в `.tool-versions` і `ARG` разом (один раз на початку роботи). Береться тег, для якого опубліковано обидві архітектури.
- Обидва базові образи multi-arch, а Docker обирає архітектуру хоста. Ні `--platform`, ні QEMU не потрібні.
- **Перевірка amd64 на Apple Silicon** можлива лише через емуляцію QEMU, а під нею JIT Erlang падає. Для крос-збірки є прапор, на звичайну збірку він не впливає:
  `docker buildx build --platform linux/amd64 --build-arg ERL_FLAGS="+JMsingle true" --target final .`
  Перевірено: образ amd64 збирається, реліз запускається під емуляцією (з тим самим `ERL_FLAGS`) і генерує ідентичний сезон. На справжньому amd64-хості прапор не потрібен.
- `rel/start`: `bin/pigeon eval "Pigeon.Release.migrate()" && exec bin/pigeon start`. Міграції ідемпотентні, тому повторний `up` безпечний.
- `.dockerignore`: `_build`, `deps`, `.git`, `tmp`, `node_modules` (менший контекст, швидша збірка).

## 4. Змінні середовища

| Змінна | Сервіс | Значення за замовчуванням | Призначення |
|---|---|---|---|
| `DATABASE_URL` | app, test | `ecto://pigeon:pigeon@db/pigeon` | Підключення до Postgres |
| `SECRET_KEY_BASE` | app | фіксоване в compose | Потрібне Phoenix; локально, не секрет |
| `PHX_HOST`, `PORT` | app | `localhost`, `4000` | Адреса UI/API |
| `POOL_SIZE` | app | `10` | Пул з'єднань з БД |
| `APP_URL` | simulator | `http://app:4000` | Куди слати події |
| `SIM_SEED` | simulator | `42` | Відтворюваний сезон |
| `SIM_SPEED` | simulator | `600` | Скільки секунд симуляції за 1 реальну |
| `SIM_MAX_GAP_S` | simulator | `120` | Довші паузи (тиждень між перегонами) пропускаються |
| `SIM_SEASONS` | simulator | `0` (без кінця) | Кількість сезонів |
| `SIM_EXPECTED_DIR` | simulator, test | `/expected` | Очікувані результати (пишуться в кінці кожного сезону) |
| `PIGEON_ROLE` | simulator | `simulator` | Реліз без налаштувань БД/endpoint |

Усе є в `docker-compose.yml`, тому файл `.env` для запуску не потрібен. Перевизначити значення можна через локальний `docker-compose.override.yml`; він у `.gitignore`.

## 5. Команди для рецензента

Усі команди потребують **лише Docker**: без Elixir, Node, jq чи psql на хості.

| Дія | Команда |
|---|---|
| Запуск усього | `docker compose up --build` |
| UI | http://localhost:4000/ui |
| Результати перегонів | `curl localhost:4000/races/<race_id>/results` |
| Тести | `docker compose run --rm test` |
| Звірка з відповідями симулятора | `docker compose run --rm test mix pigeon.verify` |
| Логи симулятора | `docker compose logs -f simulator` |
| Зупинка (дані лишаються) | `docker compose down` |
| Повне очищення (дані видаляються) | `docker compose down -v` |

## 6. Скрипти перевірки

- **`scripts/smoke.sh`**: наскрізна перевірка «як у рецензента» (потрібні `bash`, `git`, `curl`, які є на macOS і Linux):
  1. `git clone` репозиторію в тимчасову папку;
  2. `docker compose up -d --build`, чекати `healthy`;
  3. `POST /events` з тестовим `race` + `arrival`, перевірити `GET /results`;
  4. `docker compose down` → `up -d` → ті самі результати (вимога 3);
  5. `docker compose run --rm test`;
  6. `docker compose down -v`, прибрати папку.
- **`mix pigeon.verify`**: читає `/expected/*.json` від симулятора, порівнює з `GET /races/:id/results`, друкує розбіжності й завершується з кодом ≠ 0, якщо вони є.
- Перед відправкою репозиторію `scripts/smoke.sh` запускається на arm64 (Apple Silicon) і, якщо є можливість, на amd64.

## 7. Локальна розробка (необов'язково)

Для розробника з Elixir на хості:

```
docker compose up -d db        # тільки Postgres
mix setup && iex -S mix phx.server
```

Для цього `db` тимчасово треба відкрити на порт `5432` через `docker-compose.override.yml`. Версії інструментів задає `.tool-versions` (asdf/mise).

## 8. Поза рамками

CI/CD, реєстр образів, хмарне розгортання, TLS, бекапи БД, моніторинг і метрики, секрет-менеджмент. Усе це не потрібне для локального запуску за вимогами. Якщо буде час, найпростіше доповнення — GitHub Actions з `scripts/smoke.sh` на `ubuntu-latest` (amd64) і `ubuntu-24.04-arm` (arm64).
