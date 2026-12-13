defmodule Pigeon.Club.Bundle do
  @moduledoc """
  Everything `Pigeon.Scoring` needs to compute one race, loaded from the
  database and converted to plain maps, so scoring never depends on Ash.

    * the race and its entries;
    * every timer event (any type) of every timer that reported an arrival
      for this race: clock correction needs the timer's whole history;
    * every ring replacement: a replacement may be reported after the race.
  """
  alias Pigeon.Club

  @type t :: %{
          race: map(),
          entries: [map()],
          timer_events: [map()],
          ring_replacements: [map()]
        }

  @spec load(String.t()) :: {:ok, t()} | {:error, :not_found}
  def load(race_id) do
    case Club.get_race(race_id, load: [:entries]) do
      {:ok, nil} ->
        {:error, :not_found}

      {:ok, race} ->
        arrivals = Club.timer_events_for_race!(race_id)
        timer_ids = arrivals |> Enum.map(& &1.timer_id) |> Enum.uniq()

        {:ok,
         %{
           race: %{
             race_id: race.race_id,
             release_at: race.release_at,
             distances_m: race.distances_m
           },
           entries: Enum.map(race.entries, &%{ring: &1.ring, loft_id: &1.loft_id}),
           timer_events: timer_ids |> Club.timer_events_for_timers!() |> Enum.map(&timer_event/1),
           ring_replacements:
             Enum.map(
               Club.list_ring_replacements!(),
               &%{old_ring: &1.old_ring, new_ring: &1.new_ring}
             )
         }}
    end
  end

  defp timer_event(e) do
    Map.take(e, [:type, :timer_id, :seq, :clock, :race_id, :ring, :true_time])
  end
end
