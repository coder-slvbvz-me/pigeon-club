defmodule Pigeon.Club.Birds do
  @moduledoc """
  Birds for the UI (spec 013): race results of the whole season from
  `Pigeon.Club.race_results/1`, aggregated by the pure `Pigeon.Scoring.Birds`.
  """

  alias Pigeon.Scoring.Birds

  @spec list() :: [map()]
  def list do
    results =
      Pigeon.Club.list_races!()
      |> Enum.map(&Pigeon.Club.race_results!(&1.race_id))
      |> Enum.reject(&is_nil/1)

    replacements =
      Enum.map(
        Pigeon.Club.list_ring_replacements!(),
        &%{old_ring: &1.old_ring, new_ring: &1.new_ring}
      )

    Birds.build(results, replacements, DateTime.utc_now())
  end

  @spec get(String.t()) :: map() | nil
  def get(ring), do: Birds.find(list(), ring)
end
