# 001 — План: каркас проєкту

## Підхід
Генеруємо проєкт офіційними генераторами, щоб не писати boilerplate руками і щоб агенти бачили стандартну структуру Phoenix/Ash.

```
mix archive.install hex igniter_new
mix igniter.new pigeon --with phx.new \
  --with-args "--no-mailer --no-dashboard --no-gettext" \
  --install ash,ash_postgres,ash_phoenix
```

Репозиторій уже не порожній (`docs/`, `.claude/`, `.gitignore`), тому генеруємо в тимчасову папку і переносимо вміст у корінь, зливаючи `.gitignore` вручну.

## Файли
| Файл | Зміна |
|---|---|
| `mix.exs` | + `stream_data` (only: :test) |
| `config/config.exs` | `config :pigeon, ash_domains: [Pigeon.Club]` |
| `lib/pigeon/club.ex` | порожній `use Ash.Domain` |
| `lib/pigeon/release.ex` | `migrate/0` (стандартний шаблон Phoenix release) |
| `lib/pigeon_web/router.ex` | scopes `/` (redirect), `/ui` (:browser), API (:api), `/health` |
| `lib/pigeon_web/controllers/health_controller.ex` | `SELECT 1` через `Pigeon.Repo` |
| `.tool-versions` | elixir, erlang |
| `config/runtime.exs` | `DATABASE_URL`, `SECRET_KEY_BASE`, `PORT`, `PHX_HOST` з env (генератор дає більшість) |

## Ризики
- Генератор може запропонувати інтерактивні питання → використовуємо `--yes`.
- Версії Ash і Phoenix мають бути сумісні; беремо ті, що поставить igniter, і фіксуємо `mix.lock`.
