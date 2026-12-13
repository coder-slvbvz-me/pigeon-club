---
name: acceptance-check
description: Verify the pigeon club app against acceptance criteria of every spec in .claude/docs/specs and the mandatory requirements of the brief. Use when the app is complete, before hand-off, or when asked whether specs/requirements are met. Ticks checkboxes with evidence and produces a report in .claude/reports/.
---

# Перевірка відповідності критеріям приймання

Відповідь на питання «чи зроблено те, що обіцяли». Кожне «так» має бути підтверджене **доказом**: тестом, командою з виводом або посиланням на код. Без доказу критерій не вважається виконаним.

## Джерела критеріїв
1. **Обов'язкові вимоги брифу** — `.claude/docs/IDEA.md`, розділи «Обов'язкові вимоги», «Протокол», «Що здати».
2. **Specs** — `.claude/docs/specs/*/spec.md`, розділ «Критерії приймання». Пріоритети — в `.claude/docs/specs/README.md`.
3. **Припущення** — `.claude/docs/ARCH.md` §8 і `.claude/docs/ASSUMPTIONS.md` (якщо є): кожне має бути реалізоване саме так, як записано.

## Кроки

1. Зібрати всі критерії в таблицю: `ID | джерело | критерій`. ID: `REQ-1..5` для брифу, `001.1`, `001.2`… для specs.
2. Для кожного критерію знайти доказ:
   - **тест** — назва тесту, що його перевіряє (`grep` по `test/`); прогнати саме цей тест;
   - **команда** — виконати й зберегти вивід (скорочено);
   - **код** — `файл:рядок`, якщо критерій структурний.
   Якщо тесту немає, а критерій перевіряється автоматично, — **дописати тест**, а не лише перевірити руками.
3. Обов'язкові вимоги брифу перевірити наживо:
   - REQ-1: `docker compose up -d --build` → три сервіси, `app` healthy, симулятор шле події (`docker compose logs simulator`);
   - REQ-2: `POST /events` і `GET /races/{id}/results` за протоколом (формат відповіді точно `[{"ring", "speed_m_per_min"}]`);
   - REQ-3: `docker compose down` → `up -d` → результати ті самі;
   - REQ-4: архітектура хоста (`uname -m`) + `docker buildx build --platform linux/amd64,linux/arm64 .` проходить;
   - REQ-5: `git grep` по конфігах — немає хмарних URL, ключів, платних сервісів.
4. Звірити протокол дослівно з `IDEA.md`: назви полів, типи подій, коди відповідей, округлення до 2 знаків, сортування.
5. Звірити припущення: кожне з ARCH §8 має тест або явну позначку «не реалізовано».
6. Оновити чекбокси в `spec.md` (`- [x]`) **лише** для підтверджених критеріїв. Невиконані — залишити `- [ ]` і записати в `.claude/docs/TODO.md` з причиною.
7. Перевірити, що P0 specs виконані повністю. Невиконаний P0 — блокер здачі: повідомити користувачу першим рядком.

## Звіт
`.claude/reports/acceptance-check.md`:

```
# Acceptance check — <дата>, коміт <sha>
Підсумок: P0 x/y, P1 x/y, P2 x/y, вимоги брифу x/5
| ID | Критерій | Статус | Доказ |
|---|---|---|---|
| REQ-1 | docker compose up піднімає все | ✅ | `docker compose ps` … |
| 004.2 | Повтор події → 202 duplicate | ✅ | test/pigeon_web/protocol_test.exs:"duplicate" |
| 011.1 | ... | ❌ | не реалізовано → TODO.md |
## Розбіжності з протоколом / припущеннями
```
Закомітити звіт і оновлені specs.
