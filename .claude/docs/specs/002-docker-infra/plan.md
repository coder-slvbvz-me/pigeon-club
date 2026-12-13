# 002 — План: Docker та compose

## Підхід
Беремо стандартний Dockerfile з `mix phx.gen.release --docker` як основу і адаптуємо: non-root, `curl`, `rel/start`. Compose пишемо за [INFRA §2](../../../../docs/INFRA.md).

## Кроки
1. `mix phx.gen.release --docker` → `Dockerfile`, `.dockerignore`, `rel/overlays/bin/*`.
2. Перевірити, що `ELIXIR_IMAGE` тег має amd64 і arm64 (`docker manifest inspect`).
3. Додати `curl` у runtime-етап, `USER nobody` (або власного користувача).
4. `rel/overlays/bin/start`: міграції + `exec bin/pigeon start` (потрапляє в реліз через overlays).
5. `docker-compose.yml` із сервісами `db`, `app`, `simulator`, `test` (profile).
6. Простий плейсхолдер симулятора (`Pigeon.Simulator.run/0` логує і спить), щоб compose був зелений до 008.
7. Прогнати `up` → `down` → `up` → `down -v`.

## Файли
`Dockerfile`, `.dockerignore`, `docker-compose.yml`, `rel/overlays/bin/start`, `lib/pigeon/simulator.ex` (заглушка).

## Ризики
- `esbuild`/`tailwind` качають бінарники при збірці → потрібен інтернет під час `build` (допустимо: безкоштовно, без ключів). Перевірити обидві архітектури.
- Debian-версії в `hexpm/elixir` і runtime-образі мають збігатися (glibc/openssl).
- `test`-сервіс на етапі `build` має `MIX_ENV=prod` збірку → у `test` команді спочатку `mix deps.get` для test-залежностей; або окремий target `test`.
