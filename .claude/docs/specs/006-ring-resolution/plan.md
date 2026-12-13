# 006 — План: заміна кілець

## Підхід
Граф `new_ring → old_ring`. Для кільця йдемо по ребрах назад, доки не потрапимо в кільце з `entries` або не закінчаться ребра. Обмеження глибини = кількість ребер (захист від циклів).

## Алгоритм
```
edges = replacements |> uniq |> group_by(new_ring)
resolve(ring):
  ring in entries → {:ok, ring}
  edges[ring] == [old]  → resolve(old) з visited
  edges[ring] має > 1   → {:error, :ambiguous}
  ring in visited       → {:error, :cycle}
  немає ребра           → {:error, :not_entered}
```
Додатково: якщо `old` має кілька різних `new` — аномалія `:branching` (на розв'язання `new` не впливає, поки кожен `new` веде в один `old`).
Конфлікт «нове кільце = кільце іншого учасника» перевіряється в 007, бо потребує контексту перегонів.

## Файли
`lib/pigeon/scoring/rings.ex`, `test/pigeon/scoring/rings_test.exs`.
