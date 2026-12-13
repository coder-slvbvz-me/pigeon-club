defmodule Pigeon.Scoring.Birds do
  @moduledoc """
  A bird's season (spec 013), built from the race results `Pigeon.Scoring`
  already computed. Pure: takes `Pigeon.Scoring.Result`s and ring
  replacements as plain maps.

  A bird is identified by its first ring (`Rings.root/2`), so a ring
  replacement does not split its history.

  Definitions (also shown in the UI):

    * a start is a race the bird was entered in;
    * a start is *judged* unless its result is unknown for reasons that are
      not the bird's: the timer clock was not checked (`:unverified_clock`),
      the race has no distance for the loft (`:no_distance`), or the race
      may still be going on and the bird has not arrived yet (`:in_flight`);
    * a race may still be going on when it is the latest race released and
      less than `@open_hours` hours have passed since the release;
    * **reliability** = arrived ÷ judged starts;
    * **lost share** = no arrival ÷ judged starts;
    * the reliability ranking only lists birds with at least
      `@min_judged` judged starts.
  """

  alias Pigeon.Scoring.Rings

  @min_judged 3
  @open_hours 24
  @not_judged [:unverified_clock, :no_distance, :in_flight]

  def min_judged, do: @min_judged

  @spec build([Pigeon.Scoring.Result.t()], [map()], DateTime.t()) :: [map()]
  def build(results, replacements, now) do
    graph = Rings.build(replacements)
    results = Enum.sort_by(results, & &1.release_at, DateTime)
    open = open_race(results, now)

    results
    |> Enum.flat_map(&starts(&1, &1.race_id == open))
    |> Enum.group_by(&Rings.root(graph, &1.ring))
    |> Enum.map(fn {root, starts} -> bird(root, starts) end)
    |> Enum.sort_by(& &1.ring)
  end

  @doc "Birds with enough judged starts, most reliable first."
  def reliability_ranking(birds) do
    birds
    |> Enum.filter(&(&1.judged >= @min_judged))
    |> Enum.sort(
      &before?({&1.reliability, &1.arrived, &1.ring}, {&2.reliability, &2.arrived, &2.ring})
    )
  end

  @doc "Birds that failed to arrive at least once, most often first."
  def most_lost(birds) do
    birds
    |> Enum.filter(&(&1.lost > 0))
    |> Enum.sort(&before?({&1.lost_share, &1.lost, &1.ring}, {&2.lost_share, &2.lost, &2.ring}))
  end

  # Share descending, then count descending, then ring ascending. Decimals
  # must be compared with Decimal.compare/2: term order of the structs is
  # not numeric order.
  defp before?({share_a, n_a, ring_a}, {share_b, n_b, ring_b}) do
    case Decimal.compare(share_a, share_b) do
      :gt -> true
      :lt -> false
      :eq -> if n_a != n_b, do: n_a > n_b, else: ring_a <= ring_b
    end
  end

  @doc "The bird whose history contains `ring` (any of its rings)."
  def find(birds, ring), do: Enum.find(birds, &(ring in &1.rings))

  @doc "The race that may still be going on, if any (see moduledoc)."
  def open_race(results, now) do
    case List.last(Enum.sort_by(results, & &1.release_at, DateTime)) do
      nil ->
        nil

      latest ->
        if DateTime.diff(now, latest.release_at, :hour) < @open_hours,
          do: latest.race_id
    end
  end

  defp starts(result, open?) do
    base = %{race_id: result.race_id, release_at: result.release_at}

    Enum.map(result.ranked, fn r ->
      Map.merge(base, %{
        ring: r.ring,
        loft_id: r.loft_id,
        status: :arrived,
        place: r.place,
        speed: r.speed,
        arrived_ring: r.arrival.ring
      })
    end) ++
      Enum.map(result.unranked, fn u ->
        Map.merge(base, %{
          ring: u.ring,
          loft_id: u.loft_id,
          status: if(open? and u.reason == :no_arrival, do: :in_flight, else: u.reason),
          place: nil,
          speed: nil,
          arrived_ring: nil
        })
      end)
  end

  defp bird(root, starts) do
    judged = Enum.reject(starts, &(&1.status in @not_judged))
    arrived = Enum.filter(starts, &(&1.status == :arrived))
    lost = Enum.count(starts, &(&1.status == :no_arrival))
    speeds = Enum.map(arrived, & &1.speed)

    rings =
      starts
      |> Enum.flat_map(&[&1.ring, &1.arrived_ring])
      |> Enum.reject(&is_nil/1)
      |> then(&[root | &1])
      |> Enum.uniq()

    %{
      ring: root,
      rings: rings,
      loft_id: List.last(starts).loft_id,
      starts: starts,
      start_count: length(starts),
      judged: length(judged),
      arrived: length(arrived),
      lost: lost,
      reliability: share(length(arrived), length(judged)),
      lost_share: share(lost, length(judged)),
      avg_speed: mean(speeds, 2),
      median_speed: median(speeds),
      avg_place: arrived |> Enum.map(&Decimal.new(&1.place)) |> mean(1)
    }
  end

  defp share(_, 0), do: Decimal.new(0)
  defp share(n, d), do: Decimal.div(n, d) |> Decimal.round(4, :half_up)

  defp mean([], _), do: nil

  defp mean(values, places),
    do:
      values
      |> Enum.reduce(&Decimal.add/2)
      |> Decimal.div(length(values))
      |> Decimal.round(places, :half_up)

  defp median([]), do: nil

  defp median(values) do
    sorted = Enum.sort(values, Decimal)
    n = length(sorted)

    if rem(n, 2) == 1,
      do: Enum.at(sorted, div(n, 2)),
      else:
        Decimal.add(Enum.at(sorted, div(n, 2) - 1), Enum.at(sorted, div(n, 2)))
        |> Decimal.div(2)
        |> Decimal.round(2, :half_up)
  end
end
