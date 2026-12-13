defmodule Pigeon.Simulator.Season do
  @moduledoc """
  Generates one simulated season (spec 008). Pure and deterministic: the
  same seed gives the same season, the same events and the same answers.

  The season is built from the *truth* (true times, which bird is which,
  which ring it physically wears) and then observed the way the club would:

    * timers number their events with `seq` and report their own `clock`,
      which is reset by power cuts and fixed only by a judge's clock check
      (sometimes before the next race, sometimes never);
    * owners report lost rings on time, late, or never;
    * timers record pre-release visits, repeated entries and birds that
      were not entered;
    * events are sent with small delays (reordering), in bursts after
      hours of silence, and sometimes twice.

  `expected` is computed from the truth, not through `Pigeon.Scoring`, so
  comparing the two is a real check. A bird is expected in the results only
  if the protocol makes its result knowable: its ring can be traced to the
  entry through reported replacements, and its first arrival after the
  release has a verifiable time and is not preceded by an arrival that
  cannot be placed before the release.
  """

  @reset_epoch ~U[2000-01-01 00:00:00Z]
  @first_release ~U[2026-05-02 07:00:00Z]

  @defaults [lofts: 6, birds_per_loft: 6, races: 6, season: 1]

  # Probabilities of the simulated faults and noise
  @p_entered 0.75
  @p_pre_release_visit 0.10
  @p_repeat_arrival 0.30
  @p_stray_visit 0.30
  @p_power_cut 0.25
  @p_check_after_cut 0.60
  @p_check_before_next_race 0.50
  @p_burst 0.20
  @p_duplicate 0.10
  @p_ring_loss 0.07

  defstruct [:season, :seed, :lofts, :races, :sends, :expected, :stats]

  @type send :: %{send_at: DateTime.t(), order: non_neg_integer(), event: map()}
  @type t :: %__MODULE__{
          season: pos_integer(),
          seed: integer(),
          lofts: [map()],
          races: [map()],
          sends: [send()],
          expected: %{String.t() => [map()]},
          stats: map()
        }

  @spec generate(integer(), keyword()) :: t()
  def generate(seed, opts \\ []) do
    opts = Keyword.merge(@defaults, opts)
    season = opts[:season]
    :rand.seed(:exsss, {seed, season, 20_260_601})

    lofts =
      for i <- 1..opts[:lofts] do
        loft_id = "L" <> pad(i, 2)
        %{loft_id: loft_id, timer_id: "T-#{loft_id}" <> season_suffix(season)}
      end

    birds =
      for {loft, li} <- Enum.with_index(lofts), j <- 1..opts[:birds_per_loft] do
        ring = "UA-26-#{season}" <> pad(li * opts[:birds_per_loft] + j, 4)

        %{
          bird: ring,
          loft_id: loft.loft_id,
          timer_id: loft.timer_id,
          speed: uniform(950.0, 1450.0),
          loss: uniform(0.03, 0.20),
          # physical rings in order and how each replacement was reported
          rings: [ring],
          modes: [],
          known: ring,
          pending_known: nil
        }
      end
      |> Map.new(&{&1.bird, &1})

    start = DateTime.add(@first_release, (season - 1) * (opts[:races] + 2) * 7, :day)

    state = %{
      season: season,
      birds: birds,
      happenings: [],
      races: [],
      ring_sends: [],
      unchecked: MapSet.new(),
      ring_counter: 0,
      stats: %{
        power_cuts: 0,
        unchecked_cuts: 0,
        ring_losses: %{on_time: 0, late: 0, forgotten: 0}
      }
    }

    state =
      Enum.reduce(0..(opts[:races] - 1), state, fn i, state ->
        release =
          start
          |> DateTime.add(i * 7, :day)
          |> DateTime.add(rand_int(0, 90), :minute)

        race_round(state, %{
          index: i,
          last?: i == opts[:races] - 1,
          race_id: "S#{season}-R" <> pad(i + 1, 2),
          release: release,
          lofts: lofts
        })
      end)

    races = Enum.reverse(state.races)
    timer_events = observe_timers(state.happenings)
    sends = schedule(races, timer_events, state.ring_sends)

    %__MODULE__{
      season: season,
      seed: seed,
      lofts: lofts,
      races: races,
      sends: sends,
      expected: expected(races, timer_events, state.birds),
      stats:
        Map.merge(state.stats, %{
          races: length(races),
          sends: length(sends),
          duplicates: Enum.count(sends, & &1[:duplicate?]),
          timer_events: length(timer_events)
        })
    }
  end

  # -- one race ---------------------------------------------------------------

  defp race_round(state, ctx) do
    %{release: release, race_id: race_id, lofts: lofts} = ctx
    base = rand_int(80_000, 400_000)
    distances = Map.new(lofts, &{&1.loft_id, base + rand_int(-8_000, 8_000)})
    weather = uniform(0.85, 1.10)

    {entered, others} =
      state.birds
      |> Map.values()
      |> Enum.sort_by(& &1.bird)
      |> Enum.split_with(fn _ -> chance(@p_entered) end)

    entries = Enum.map(entered, &%{ring: &1.known, loft_id: &1.loft_id, bird: &1.bird})

    {checks, unchecked} = judge_checks(state.unchecked, release)

    arrivals =
      Enum.flat_map(entered, &bird_arrivals(&1, release, race_id, distances[&1.loft_id], weather))

    strays =
      for bird <- others, chance(@p_stray_visit) do
        happening(bird.timer_id, :arrival, DateTime.add(release, rand_int(30, 400), :minute),
          ring: hd(Enum.reverse(bird.rings)),
          race_id: race_id,
          bird: bird.bird
        )
      end

    {cuts, unchecked, stats} =
      Enum.reduce(lofts, {[], unchecked, state.stats}, &power_cut(&1, &2, release))

    bursts =
      for loft <- lofts,
          chance(@p_burst),
          do: {loft.timer_id, release, DateTime.add(release, 7, :hour)}

    race = %{
      race_id: race_id,
      release_at: release,
      distances_m: distances,
      entries: entries,
      bursts: bursts
    }

    state = %{
      state
      | happenings: checks ++ arrivals ++ strays ++ cuts ++ state.happenings,
        races: [race | state.races],
        unchecked: unchecked,
        stats: stats
    }

    state
    |> apply_pending_known()
    |> then(&if(ctx.last?, do: &1, else: lose_rings(&1, release)))
  end

  # A judge may check clocks left unchecked since a power cut before this race.
  defp judge_checks(unchecked, release) do
    Enum.reduce(unchecked, {[], unchecked}, fn timer_id, {acc, set} ->
      if chance(@p_check_before_next_race),
        do:
          {[happening(timer_id, :clock_check, DateTime.add(release, -3, :hour)) | acc],
           MapSet.delete(set, timer_id)},
        else: {acc, set}
    end)
  end

  defp bird_arrivals(bird, release, race_id, distance, weather) do
    ring = hd(Enum.reverse(bird.rings))

    arrive =
      &happening(bird.timer_id, :arrival, &1, ring: ring, race_id: race_id, bird: bird.bird)

    pre =
      if chance(@p_pre_release_visit),
        do: [arrive.(DateTime.add(release, -rand_int(20, 240), :minute))],
        else: []

    pre ++ main_arrivals(bird, arrive, release, distance, weather)
  end

  defp main_arrivals(bird, arrive, release, distance, weather) do
    if chance(bird.loss) do
      []
    else
      minutes = distance / (bird.speed * weather * uniform(0.93, 1.07))
      first = DateTime.add(release, round(minutes * 60), :second)

      repeat =
        if chance(@p_repeat_arrival),
          do: [arrive.(DateTime.add(first, rand_int(1, 40), :minute))],
          else: []

      [arrive.(first) | repeat]
    end
  end

  defp power_cut(loft, {acc, set, stats} = state, release) do
    if chance(@p_power_cut) do
      cut_at = DateTime.add(release, rand_int(-60, 300), :minute)
      cut = happening(loft.timer_id, :power_on, cut_at)
      stats = Map.update!(stats, :power_cuts, &(&1 + 1))

      if chance(@p_check_after_cut) do
        check =
          happening(loft.timer_id, :clock_check, DateTime.add(cut_at, rand_int(20, 400), :minute))

        {[cut, check | acc], MapSet.delete(set, loft.timer_id), stats}
      else
        {[cut | acc], MapSet.put(set, loft.timer_id),
         Map.update!(stats, :unchecked_cuts, &(&1 + 1))}
      end
    else
      state
    end
  end

  # Late reports reach the club after the race that followed the loss.
  defp apply_pending_known(state) do
    birds =
      Map.new(state.birds, fn {id, b} ->
        if b.pending_known,
          do: {id, %{b | known: b.pending_known, pending_known: nil}},
          else: {id, b}
      end)

    %{state | birds: birds}
  end

  defp lose_rings(state, release) do
    state.birds
    |> Map.values()
    |> Enum.sort_by(& &1.bird)
    |> Enum.reduce(state, fn bird, state ->
      if chance(@p_ring_loss), do: lose_ring(bird, state, release), else: state
    end)
  end

  defp lose_ring(bird, state, release) do
    counter = state.ring_counter + 1
    old = List.last(bird.rings)
    new = "UA-26-9#{state.season}" <> pad(counter, 3)
    mode = report_mode(:rand.uniform())
    report = %{"type" => "ring_replaced", "old_ring" => old, "new_ring" => new}
    {bird, sends} = report_ring(mode, bird, new, {release, report}, state.ring_sends)
    bird = %{bird | rings: bird.rings ++ [new], modes: bird.modes ++ [mode]}

    %{
      state
      | birds: Map.put(state.birds, bird.bird, bird),
        ring_sends: sends,
        ring_counter: counter,
        stats: update_in(state.stats, [:ring_losses, mode], &(&1 + 1))
    }
  end

  defp report_mode(roll) when roll < 0.7, do: :on_time
  defp report_mode(roll) when roll < 0.9, do: :late
  defp report_mode(_roll), do: :forgotten

  defp report_ring(:on_time, bird, new, {release, report}, sends),
    do: {%{bird | known: new}, [{DateTime.add(release, 6, :day), report} | sends]}

  defp report_ring(:late, bird, new, {release, report}, sends),
    do: {%{bird | pending_known: new}, [{DateTime.add(release, 8, :day), report} | sends]}

  defp report_ring(:forgotten, bird, _new, _report, sends), do: {bird, sends}

  defp happening(timer_id, kind, true_time, extra \\ []) do
    Map.merge(
      %{timer_id: timer_id, kind: kind, true_time: true_time, ring: nil, race_id: nil, bird: nil},
      Map.new(extra)
    )
  end

  # -- what the timers report -------------------------------------------------

  # Orders each timer's happenings in real time, numbers them with seq and
  # derives the clock reading: true time until the first power cut, then
  # counting from the reset epoch since the last cut.
  defp observe_timers(happenings) do
    kind_order = %{power_on: 0, clock_check: 1, arrival: 2}

    happenings
    |> Enum.group_by(& &1.timer_id)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.flat_map(fn {_timer, list} ->
      list
      |> Enum.sort_by(&{DateTime.to_unix(&1.true_time), kind_order[&1.kind], &1.bird || ""})
      |> Enum.map_reduce({1, 0, 0}, &observe/2)
      |> elem(0)
      |> mark_verifiable()
    end)
  end

  # seq, clock reading and clock segment of one happening.
  defp observe(h, {seq, offset, segment}) do
    {offset, segment} =
      if h.kind == :power_on,
        do: {DateTime.diff(h.true_time, @reset_epoch), segment + 1},
        else: {offset, segment}

    event = Map.merge(h, %{seq: seq, clock: DateTime.add(h.true_time, -offset), segment: segment})
    {event, {seq + 1, offset, segment}}
  end

  defp mark_verifiable(events) do
    checked =
      events |> Enum.filter(&(&1.kind == :clock_check)) |> MapSet.new(& &1.segment)

    Enum.map(
      events,
      &Map.put(&1, :verifiable?, &1.segment == 0 or MapSet.member?(checked, &1.segment))
    )
  end

  # -- sending schedule -------------------------------------------------------

  defp schedule(races, timer_events, ring_sends) do
    race_sends =
      Enum.map(races, fn race ->
        {DateTime.add(race.release_at, -2, :hour), race_event(race)}
      end)

    bursts = Enum.flat_map(races, & &1.bursts)

    timer_sends = Enum.map(timer_events, &{send_time(&1, bursts), timer_event(&1)})

    (race_sends ++ timer_sends ++ ring_sends)
    |> Enum.flat_map(fn {at, event} ->
      if chance(@p_duplicate),
        do: [{at, event, false}, {DateTime.add(at, rand_int(1, 600), :second), event, true}],
        else: [{at, event, false}]
    end)
    |> Enum.with_index()
    |> Enum.map(fn {{at, event, dup?}, i} ->
      %{send_at: at, order: i, event: event, duplicate?: dup?}
    end)
    |> Enum.sort_by(&{DateTime.to_unix(&1.send_at), &1.order})
  end

  # A timer that was offline sends its backlog in a burst when it is back.
  defp send_time(e, bursts) do
    case Enum.find(bursts, fn {timer, from, to} ->
           timer == e.timer_id and in_window?(e.true_time, from, to)
         end) do
      {_, _, to} -> DateTime.add(to, rand_int(0, 3600), :second)
      nil -> DateTime.add(e.true_time, rand_int(0, 20), :second)
    end
  end

  defp in_window?(t, from, to),
    do: DateTime.compare(t, from) != :lt and DateTime.compare(t, to) == :lt

  defp race_event(race) do
    %{
      "type" => "race",
      "race_id" => race.race_id,
      "release_at" => iso(race.release_at),
      "entries" => Enum.map(race.entries, &%{"ring" => &1.ring, "loft_id" => &1.loft_id}),
      "distances_m" => race.distances_m
    }
  end

  defp timer_event(%{kind: :arrival} = e),
    do: %{
      "type" => "arrival",
      "timer_id" => e.timer_id,
      "seq" => e.seq,
      "race_id" => e.race_id,
      "ring" => e.ring,
      "clock" => iso(e.clock)
    }

  defp timer_event(%{kind: :power_on} = e),
    do: %{"type" => "power_on", "timer_id" => e.timer_id, "seq" => e.seq, "clock" => iso(e.clock)}

  defp timer_event(%{kind: :clock_check} = e),
    do: %{
      "type" => "clock_check",
      "timer_id" => e.timer_id,
      "seq" => e.seq,
      "clock" => iso(e.clock),
      "true_time" => iso(e.true_time)
    }

  # -- answers from the truth -------------------------------------------------

  defp expected(races, timer_events, birds) do
    by_timer = Enum.group_by(timer_events, & &1.timer_id)

    known =
      Map.new(by_timer, fn {timer, events} ->
        {timer,
         for(e <- events, e.verifiable? or e.kind == :clock_check, do: {e.seq, e.true_time})}
      end)

    Map.new(races, fn race ->
      results =
        race.entries
        |> Enum.flat_map(&entry_result(&1, race, birds[&1.bird], by_timer, known))
        |> Enum.sort(&faster_or_equal?/2)
        |> Enum.map(&%{"ring" => &1.ring, "speed_m_per_min" => Decimal.to_float(&1.speed)})

      {race.race_id, results}
    end)
  end

  # The bird's result if the club can know it: the first arrival after the
  # release, with a known clock and a ring traceable to the entry.
  defp entry_result(entry, race, bird, by_timer, known) do
    arrivals =
      by_timer
      |> Map.get(bird.timer_id, [])
      |> Enum.filter(
        &(&1.kind == :arrival and &1.bird == bird.bird and &1.race_id == race.race_id)
      )
      |> Enum.sort_by(& &1.seq)

    with [_ | _] <- arrivals,
         true <- traceable?(bird, entry.ring, hd(arrivals).ring),
         %{} = first <-
           Enum.find(arrivals, &(not before_release?(&1, known[bird.timer_id], race.release_at))),
         true <- first.verifiable? and DateTime.compare(first.true_time, race.release_at) == :gt do
      [
        %{
          ring: entry.ring,
          speed: speed(race.distances_m[entry.loft_id], first.true_time, race.release_at)
        }
      ]
    else
      _ -> []
    end
  end

  defp faster_or_equal?(a, b) do
    case Decimal.compare(a.speed, b.speed) do
      :gt -> true
      :lt -> false
      :eq -> a.ring <= b.ring
    end
  end

  # Can the club trace `worn` back to `entered` through reported replacements?
  defp traceable?(bird, entered, worn) do
    from = Enum.find_index(bird.rings, &(&1 == entered))
    to = Enum.find_index(bird.rings, &(&1 == worn))

    from != nil and to != nil and to >= from and
      Enum.all?(Enum.slice(bird.modes, from, to - from), &(&1 != :forgotten))
  end

  # Provably before the release from what the club can know.
  defp before_release?(arrival, known, release) do
    (arrival.verifiable? and DateTime.compare(arrival.true_time, release) != :gt) or
      Enum.any?(known, fn {seq, t} ->
        seq > arrival.seq and DateTime.compare(t, release) != :gt
      end)
  end

  defp speed(distance, arrived, release) do
    minutes = Decimal.div(Decimal.new(DateTime.diff(arrived, release)), 60)
    distance |> Decimal.new() |> Decimal.div(minutes) |> Decimal.round(2, :half_up)
  end

  # -- helpers ----------------------------------------------------------------

  defp chance(p), do: :rand.uniform() < p
  defp uniform(a, b), do: a + :rand.uniform() * (b - a)
  defp rand_int(a, b), do: a + :rand.uniform(b - a + 1) - 1
  defp pad(n, width), do: n |> Integer.to_string() |> String.pad_leading(width, "0")
  defp iso(dt), do: dt |> DateTime.truncate(:second) |> DateTime.to_iso8601()
  defp season_suffix(1), do: ""
  defp season_suffix(n), do: "-S#{n}"
end
