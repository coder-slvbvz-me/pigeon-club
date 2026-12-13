defmodule Pigeon.ScoringFixtures do
  @moduledoc "Small builders for scoring bundles and protocol events in tests."

  @release ~U[2026-06-01 07:00:00.000000Z]
  def release, do: @release

  @doc "Time on the race day, e.g. `t(\"09:00\")`."
  def t(hhmm), do: at("2026-06-01", hhmm)

  @doc "Time on a reset clock (power cut), e.g. `reset(\"02:00\")`."
  def reset(hhmm), do: at("2000-01-01", hhmm)

  defp at(day, hhmm) do
    {:ok, dt, 0} = DateTime.from_iso8601("#{day}T#{pad(hhmm)}Z")
    %{dt | microsecond: {elem(dt.microsecond, 0), 6}}
  end

  defp pad(hhmm), do: if(String.length(hhmm) == 5, do: hhmm <> ":00", else: hhmm)

  def arrival(timer, seq, ring, clock, race_id \\ "R1"),
    do: %{
      type: :arrival,
      timer_id: timer,
      seq: seq,
      ring: ring,
      clock: clock,
      race_id: race_id,
      true_time: nil
    }

  def power_on(timer, seq, clock),
    do: %{
      type: :power_on,
      timer_id: timer,
      seq: seq,
      clock: clock,
      race_id: nil,
      ring: nil,
      true_time: nil
    }

  def check(timer, seq, clock, true_time),
    do: %{
      type: :clock_check,
      timer_id: timer,
      seq: seq,
      clock: clock,
      true_time: true_time,
      race_id: nil,
      ring: nil
    }

  def bundle(opts) do
    %{
      race: %{
        race_id: Keyword.get(opts, :race_id, "R1"),
        release_at: Keyword.get(opts, :release_at, @release),
        distances_m: Keyword.get(opts, :distances_m, %{"L1" => 120_000, "L2" => 100_000})
      },
      entries:
        opts
        |> Keyword.get(:entries, [{"UA-1", "L1"}, {"UA-2", "L2"}])
        |> Enum.map(fn {ring, loft} -> %{ring: ring, loft_id: loft} end),
      timer_events: Keyword.get(opts, :events, []),
      ring_replacements:
        opts
        |> Keyword.get(:replacements, [])
        |> Enum.map(fn {o, n} -> %{old_ring: o, new_ring: n} end)
    }
  end

  @doc "Shuffles and duplicates a list with a deterministic seed."
  def shuffle_dup(list, seed) do
    :rand.seed(:exsss, {seed, seed * 7 + 1, seed * 13 + 2})
    dups = Enum.filter(list, fn _ -> :rand.uniform() < 0.5 end)
    Enum.shuffle(list ++ dups)
  end
end
