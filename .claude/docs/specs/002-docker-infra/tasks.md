# 002 — Задачі

- [ ] 002-01 `mix phx.gen.release --docker`
- [ ] 002-02 Перевірити multi-arch тег базового образу, зафіксувати в `ARG`
- [ ] 002-03 Runtime-етап: `curl`, non-root користувач
- [ ] 002-04 `rel/overlays/bin/start` (migrate + start)
- [ ] 002-05 Заглушка `Pigeon.Simulator.run/0`
- [ ] 002-06 `docker-compose.yml`: `db` + volume + healthcheck
- [ ] 002-07 `docker-compose.yml`: `app` + healthcheck + env
- [ ] 002-08 `docker-compose.yml`: `simulator` (той самий образ)
- [ ] 002-09 `docker-compose.yml`: `test` (profile, окремий target або deps для test)
- [ ] 002-10 Перевірка: `up --build` → `/ui` відкривається
- [ ] 002-11 Перевірка persistence: `down` → `up` → дані на місці
- [ ] 002-12 Перевірка `docker buildx build --platform linux/amd64,linux/arm64 .`
- [ ] 002-13 Коміт: «build: docker compose with app, db, simulator»
