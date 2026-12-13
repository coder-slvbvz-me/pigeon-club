# 009 — План: сценарії та перевірка

## Підхід
Сценарії — JSON-файли, придатні і для ExUnit, і для ручного `curl`. Спочатку пишемо їх руками для кожного збою (маленькі, читабельні), потім `combined_chaos`.

## Компоненти
1. **`test/scenarios/*.json`** — 13 сценаріїв зі spec.
2. **`test/scenarios_test.exs`** — для кожного файлу генерує тест: (а) події по порядку, (б) shuffle + duplicate з фіксованим seed. Порівнює `GET /results` з `expected`.
3. **`mix pigeon.verify`** (`lib/mix/tasks/pigeon.verify.ex`) — читає expected симулятора, робить HTTP-запити (`Req`) на `--url` (default `http://app:4000`), друкує diff по кожних перегонах. Працює і в контейнері `test`, і локально.
4. **`scripts/smoke.sh`** — `set -euo pipefail`, тимчасова папка, `trap` для `down -v` і прибирання, очікування health через цикл `curl`.

## Ризики
- Сервіс `test` для `verify` має бачити `/expected` → змонтувати `./tmp/expected` і в `test`.
- `smoke.sh` клонує поточний коміт: незакомічені зміни не потраплять (так і задумано — перевіряємо те, що отримає рецензент).
