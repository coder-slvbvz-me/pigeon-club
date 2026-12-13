# 016 — План

## Архітектура
- `PigeonWeb.Grid` — компонент `<.grid id columns rows sort empty label>`. Колонки й рядки — JSON у `data-columns` / `data-rows` контейнера з `phx-hook="DataGrid"`; усередині — `phx-update="ignore"`, куди малює hook. Коли LiveView змінює `data-rows`, викликається `updated()` і грід перемальовується зі збереженням стану.
- Для журналу (тисячі рядків) `data-rows` віддається один раз; далі — `push_event("grid:<id>", %{upsert | append})`, щоб не пересилати все на кожну подію.
- Клітинка: `%{v: текст, s: ключ сортування/фільтра, h: посилання, nav: patch|navigate, b: тон бейджа, tt: підказка, sub: другий рядок, bar: 0..1, k: вид (ring, place, time…)}` — готує сервер (`Grid.cell/2`, `Grid.time/2`).
- `assets/js/grid.js` — hook без залежностей: віртуалізація (фіксована висота рядка, абсолютне позиціювання вікна рядків), pointer events для DnD і ресайзу, стан у `localStorage` (`grid:<id>:v1`).
- `assets/js/xlsx.js` — мінімальний writer `.xlsx`: zip без стиснення (store) + CRC32, `inlineStr`, стиль заголовка.
- Sidebar: розмітка в `Layouts.app`; стан `data-sidebar` і `--sidebar-w` на `<html>` ставить nonce-скрипт у `root.html.heex` до першого кадру; тяга й згортання — делеговані слухачі в `app.js`.
- Посилання в клітинках — `<a data-phx-link="patch|redirect">`, тож навігація лишається LiveView-навігацією.

## Тести
- LiveView-тести читають `data-rows` гріда (`PigeonWeb.GridHelpers`) і звіряють з API.
- Журнал: `assert_push_event` для нових подій і повторів.
- E2E (headless Chrome): сортування, пошук, вибір діапазону, Excel, sidebar, консоль без помилок.
