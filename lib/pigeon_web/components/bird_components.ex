defmodule PigeonWeb.BirdComponents do
  @moduledoc "Shared pieces of bird pages (spec 013)."
  use Phoenix.Component

  alias Pigeon.Scoring.Birds

  @doc "`75 %` from a share like `0.75`."
  def percent(share),
    do:
      share
      |> Decimal.mult(100)
      |> Decimal.round(0, :half_up)
      |> Decimal.to_string(:normal)
      |> Kernel.<>(" %")

  @doc "What reliability means, for the column tooltip (DESIGN asks for it in one sentence)."
  def definitions do
    "Надійність — частка перегонів, у яких птах долетів, серед тих, де результат залежав від птаха: " <>
      "старти з незвіреним годинником таймера, без відстані до голубʼятні, а також останні перегони, " <>
      "поки не минула доба від випуску і птах ще в польоті, не враховуються. " <>
      "У рейтингу — птахи з щонайменше #{Birds.min_judged()} такими стартами."
  end
end
