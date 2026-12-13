defmodule Pigeon.Scoring do
  @moduledoc """
  Race results per the protocol (spec 007). Pure: takes a
  `Pigeon.Club.Bundle` and returns a `Pigeon.Scoring.Result`; no database.

  Rules:

    * flight time runs from `release_at` to the bird's *first* arrival in
      a loft after the release (earlier and repeated arrivals don't count);
    * arrivals are matched to entries through ring replacements;
    * clock readings are converted to true time (`Pigeon.Scoring.Clock`);
    * speed = distance of the entry's loft / flight minutes, computed in
      `Decimal` and rounded half-up to 2 places;
    * ranking: speed descending, then ring ascending.

  A bird is left unranked when its first arrival after the release cannot be
  established, with a reason (see `t:Pigeon.Scoring.Result.reason/0`).

  Within one timer `seq` follows real time, so an arrival in a segment
  without a clock check is still known to be before (or after) the release
  if a later (or earlier) event of the same timer has a known time before
  (or after) it. Only when the first arrival after the release might be such
  an arrival is the bird unranked as `:unverified_clock`.
  """
  alias Pigeon.Scoring.{Clock, Result, Rings}

  @spec results(Pigeon.Club.Bundle.t()) :: Result.t()
  def results(%{race: race} = bundle) do
    release = race.release_at
    lofts = Map.new(bundle.entries, &{&1.ring, &1.loft_id})
    entered = MapSet.new(Map.keys(lofts))
    graph = Rings.build(bundle.ring_replacements)

    timers = Enum.group_by(bundle.timer_events, & &1.timer_id)
    clocks = Map.new(timers, fn {id, events} -> {id, Clock.resolve(events)} end)
    known = Map.new(timers, fn {id, events} -> {id, Clock.known_times(events)} end)

    arrivals =
      bundle.timer_events
      |> Enum.filter(&(&1.type == :arrival and &1.race_id == race.race_id))
      |> Enum.uniq_by(&{&1.timer_id, &1.seq})
      |> Enum.map(fn a ->
        clock = clocks[a.timer_id][a.seq]

        %{
          timer_id: a.timer_id,
          seq: a.seq,
          ring: a.ring,
          clock: a.clock,
          true_time: clock.true_time,
          clock_status: clock.status,
          offset_us: clock.offset_us,
          power_on_seq: clock.power_on_seq,
          check_seq: clock.check_seq,
          position: position(clock.true_time, a, known[a.timer_id], release),
          entry: Rings.resolve_entry(graph, a.ring, entered)
        }
      end)
      |> Enum.map(fn
        %{entry: {:ok, entry}} = a -> Map.put(a, :ring_chain, Rings.chain(graph, a.ring, entry))
        a -> Map.put(a, :ring_chain, [a.ring])
      end)

    {matched, unmatched} = Enum.split_with(arrivals, &match?({:ok, _}, &1.entry))
    by_entry = Enum.group_by(matched, fn %{entry: {:ok, ring}} -> ring end)

    outcomes =
      for {ring, loft_id} <- lofts do
        bird_arrivals = Map.get(by_entry, ring, [])
        distance = Map.get(race.distances_m, loft_id)
        outcome(ring, loft_id, distance, release, bird_arrivals)
      end

    {ranked, unranked} = Enum.split_with(outcomes, &(&1.status == :ranked))

    ranked =
      ranked
      |> Enum.sort(&faster_or_equal?/2)
      |> Enum.with_index(1)
      |> Enum.map(fn {o, place} -> Map.put(o, :place, place) end)

    %Result{
      race_id: race.race_id,
      release_at: release,
      ranked: ranked,
      unranked: Enum.sort_by(unranked, & &1.ring),
      not_entered:
        unmatched
        |> Enum.map(fn a -> a |> Map.drop([:entry]) |> Map.put(:reason, elem(a.entry, 1)) end)
        |> Enum.sort_by(&{&1.timer_id, &1.seq}),
      anomalies:
        Enum.flat_map(Enum.sort(timers), fn {id, events} ->
          Enum.map(Clock.anomalies(events), &{:timer, id, &1})
        end) ++ ring_anomalies(bundle.ring_replacements, entered, arrivals)
    }
  end

  # Replacement problems are global; a race shows those that touch its
  # entries or the rings its timers saw.
  defp ring_anomalies(replacements, entered, arrivals) do
    relevant = MapSet.union(entered, MapSet.new(arrivals, & &1.ring))

    replacements
    |> Rings.anomalies()
    |> Enum.filter(fn a -> Enum.any?(Rings.anomaly_rings(a), &MapSet.member?(relevant, &1)) end)
    |> Enum.map(&{:rings, &1})
  end

  @doc "The protocol response: `[%{ring, speed_m_per_min}]`, fastest first."
  @spec to_protocol(Result.t()) :: [map()]
  def to_protocol(%Result{ranked: ranked}) do
    Enum.map(ranked, &%{ring: &1.ring, speed_m_per_min: Decimal.to_float(&1.speed)})
  end

  @doc """
  The protocol response ready for `Jason`: speeds are written exactly as
  rounded, with two decimals (`1000.00`, never `1.0e3`).
  """
  @spec to_json(Result.t()) :: [map()]
  def to_json(%Result{ranked: ranked}) do
    Enum.map(ranked, fn r ->
      %{ring: r.ring, speed_m_per_min: Jason.Fragment.new(Decimal.to_string(r.speed, :normal))}
    end)
  end

  # -- per bird ---------------------------------------------------------------

  defp outcome(ring, loft_id, distance, release, arrivals) do
    arrivals = Enum.sort_by(arrivals, &{&1.timer_id, &1.seq})

    base = %{
      ring: ring,
      loft_id: loft_id,
      distance_m: distance,
      arrivals: annotate(arrivals, nil)
    }

    case first_after_release(arrivals) do
      _ when is_nil(distance) ->
        Map.merge(base, %{status: :unranked, reason: :no_distance})

      nil ->
        Map.merge(base, %{status: :unranked, reason: :no_arrival})

      {:uncertain, _} ->
        Map.merge(base, %{status: :unranked, reason: :unverified_clock})

      {:ok, arrival} ->
        flight_us = DateTime.diff(arrival.true_time, release, :microsecond)

        Map.merge(base, %{
          status: :ranked,
          arrival: arrival,
          flight_us: flight_us,
          speed: speed(distance, flight_us),
          arrivals: annotate(arrivals, arrival)
        })
    end
  end

  # Explains every arrival of a bird:
  #   :counted        — the first arrival after the release, used for the speed
  #   :before_release — before (or at) the release
  #   :repeat         — after the counted one (a counted arrival is always the
  #                     first one possible, so every other is later)
  #   :unknown_time   — power cut without a clock check: time unknown
  #   :not_first      — known time after the release, but an arrival with an
  #                     unknown time may have been earlier
  defp annotate(arrivals, counted) do
    Enum.map(arrivals, fn a ->
      counted? = counted != nil and same?(a, counted)

      note =
        cond do
          counted? -> :counted
          a.position == :before -> :before_release
          counted != nil -> :repeat
          a.clock_status == :unverified -> :unknown_time
          true -> :not_first
        end

      Map.merge(a, %{counted?: counted?, note: note})
    end)
  end

  # Per timer, walk arrivals in seq order and skip the ones certainly before
  # the release. The first remaining one counts if its time is known.
  defp first_after_release(arrivals) do
    candidates =
      arrivals
      |> Enum.group_by(& &1.timer_id)
      |> Enum.map(fn {_, list} ->
        list
        |> Enum.sort_by(& &1.seq)
        |> Enum.find(&(&1.position != :before))
        |> case do
          nil -> nil
          %{position: :after, true_time: t} = a when not is_nil(t) -> {:ok, a}
          a -> {:uncertain, a}
        end
      end)
      |> Enum.reject(&is_nil/1)

    cond do
      candidates == [] -> nil
      Enum.any?(candidates, &match?({:uncertain, _}, &1)) -> {:uncertain, nil}
      true -> Enum.min_by(candidates, fn {:ok, a} -> a.true_time end, DateTime)
    end
  end

  # :before / :after the release, or :unknown when the clock is unverified
  # and no known event of the same timer pins it down.
  defp position(true_time, _arrival, _known, release) when not is_nil(true_time) do
    if DateTime.compare(true_time, release) == :gt, do: :after, else: :before
  end

  defp position(nil, %{seq: seq}, known, release) do
    cond do
      Enum.any?(known, fn {s, t} -> s > seq and DateTime.compare(t, release) != :gt end) ->
        :before

      Enum.any?(known, fn {s, t} -> s < seq and DateTime.compare(t, release) == :gt end) ->
        :after

      true ->
        :unknown
    end
  end

  defp speed(distance_m, flight_us) do
    distance =
      if is_float(distance_m), do: Decimal.from_float(distance_m), else: Decimal.new(distance_m)

    minutes = Decimal.div(Decimal.new(flight_us), Decimal.new(60_000_000))

    distance
    |> Decimal.div(minutes)
    |> Decimal.round(2, :half_up)
  end

  defp faster_or_equal?(a, b) do
    case Decimal.compare(a.speed, b.speed) do
      :gt -> true
      :lt -> false
      :eq -> a.ring <= b.ring
    end
  end

  defp same?(a, b), do: a.timer_id == b.timer_id and a.seq == b.seq
end
