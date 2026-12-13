---
name: security-check
description: Final security review of the pigeon club app (Phoenix/Ash/Postgres, docker compose). Use when the app is complete, before hand-off, or when asked to check security, vulnerabilities, dependencies, secrets or the Docker setup. Produces a report in .claude/reports/.
---

# Перевірка безпеки коду

Застосунок локальний, без автентифікації (так задумано, див. `.claude/docs/ARCH.md` §9). Тому перевіряємо реальні ризики цього контексту: невалідні або зловмисні події, вразливі залежності, секрети, Docker. Не вигадувати загроз, яких у моделі немає (наприклад, «немає логіну» — це рішення, а не вразливість; згадати один раз у звіті).

## Кроки

1. **Статичний аналіз Phoenix**
   `mix sobelow --config` (або `mix sobelow -i Config.HTTPS` — HTTPS для локального запуску свідомо вимкнено). Кожну знахідку або виправити, або пояснити у звіті й додати в `.sobelow-conf` з коментарем.
2. **Вразливі залежності**
   `mix deps.audit` (mix_audit) і `mix hex.audit` (відкликані пакети).
3. **Секрети в репозиторії**
   `git grep -nIiE '(secret|password|token|api[_-]?key|BEGIN .*PRIVATE KEY)'` і перевірити кожен збіг:
   - допустимо: `SECRET_KEY_BASE` і пароль Postgres у `docker-compose.yml`/`config/dev.exs`/`config/test.exs` з позначкою «local-only, not a secret»;
   - недопустимо: будь-які реальні ключі, токени, `.env` у git.
4. **Прийом подій (`POST /events`)** — читати `lib/pigeon/ingest*` і контролер:
   - усі поля валідуються за типом і форматом до запису; невідомий `type` → 422;
   - немає `String.to_atom/1` на даних користувача (вичерпання атомів) — лише `String.to_existing_atom` або явний мапінг;
   - немає сирого SQL з інтерполяцією; Ash/Ecto-запити параметризовані;
   - обмежено розмір тіла запиту (`Plug.Parsers` `length`), довжину рядків (`ring`, `timer_id`, `race_id`), розмір `entries`/`distances_m`;
   - дати поза розумним діапазоном і від'ємні/нульові відстані не ламають розрахунок (ділення на нуль, переповнення);
   - помилки не повертають стек-трейсів і внутрішніх даних.
5. **UI (LiveView)**
   - немає `raw/1` / `Phoenix.HTML.raw` на даних із подій (XSS через `ring`, `race_id`);
   - параметри URL (`race_id`, `timer_id`) не потрапляють у запити без валідації;
   - CSRF і secure headers з `:browser` pipeline на місці.
6. **Docker і compose**
   - runtime-образ запускається не від root (`USER nobody`);
   - назовні відкрито лише порт `4000`; Postgres не публікується;
   - базові образи — офіційні, з явними тегами (не `latest`);
   - `.dockerignore` виключає `.git`, `_build`, `deps`, локальні файли.
7. **Пошук через агентів**
   Для другої думки можна запустити агента `security-reviewer` на `git diff <перший коміт>..HEAD` — дати йому код, а не свої висновки.

## Що робити зі знахідками
- Реальна вразливість (XSS, atom exhaustion, ін'єкція, DoS одним запитом) — виправити, додати тест, що її відтворює, коміт `fix(security): ...`.
- Прийнятий ризик (немає автентифікації, HTTP без TLS локально) — один рядок у звіті з обґрунтуванням.

## Звіт
`.claude/reports/security-check.md`: таблиця перевірок (інструмент, результат), список знахідок із серйозністю (high/medium/low/accepted), що виправлено, що прийнято і чому. Закомітити.
