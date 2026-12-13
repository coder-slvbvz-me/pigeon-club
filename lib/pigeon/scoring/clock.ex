defmodule Pigeon.Scoring.Clock do
  @moduledoc """
  Converts a timer's `clock` readings into true time (spec 005).

  Facts from the protocol:

    * the clock runs at the right rate and shows true time until the first
      power cut;
    * after a power cut the clock is reset and the timer sends `power_on`;
    * later a judge compares clocks and the timer sends `clock_check`
      with its own `clock` and the `true_time`;
    * `seq` grows within a timer, so it orders events in real time.

  So the history, ordered by `seq`, splits into segments at every
  `power_on`. Segment 0 is exact. In a later segment the offset
  `true_time - clock` is constant and comes from a `clock_check` in that
  segment; without one the segment's times are unknown.

  Input events are maps with `:type`, `:seq`, `:clock` and, for checks,
  `:true_time`. Order and duplicates of the input do not matter.
  """

  @tolerance_us 1_000_000

  @type status :: :exact | :corrected | :unverified
  @type resolved :: %{
          true_time: DateTime.t() | nil,
          status: status(),
          segment: non_neg_integer(),
          offset_us: integer() | nil,
          power_on_seq: non_neg_integer() | nil,
          check_seq: non_neg_integer() | nil
        }

  @doc "Maps every event's `seq` to its true time and how it was obtained."
  @spec resolve([map()]) :: %{non_neg_integer() => resolved()}
  def resolve(events) do
    for {index, segment} <- segments(events),
        {offset, status} = segment_offset(index, segment),
        {check} = {List.first(checks(segment))},
        event <- segment,
        into: %{} do
      {event.seq,
       %{
         true_time: offset && DateTime.add(event.clock, offset, :microsecond),
         status: status,
         segment: index,
         offset_us: offset,
         power_on_seq: if(index > 0, do: hd(segment).seq),
         check_seq: if(index > 0 and check, do: check.seq)
       }}
    end
  end

  @doc """
  Every `{seq, true_time}` that is known: events in exact or corrected
  segments, plus each `clock_check`, whose true time is in the event itself.
  Sorted by `seq`.
  """
  @spec known_times([map()]) :: [{non_neg_integer(), DateTime.t()}]
  def known_times(events) do
    resolved = resolve(events)

    events
    |> Enum.uniq_by(& &1.seq)
    |> Enum.flat_map(fn event ->
      cond do
        event.type == :clock_check -> [{event.seq, event.true_time}]
        t = resolved[event.seq].true_time -> [{event.seq, t}]
        true -> []
      end
    end)
    |> Enum.sort()
  end

  @doc """
  Problems worth showing to the club:

    * `{:unverified_segment, segment, first_seq}` — power cut without a clock check;
    * `{:inconsistent_checks, segment, [seq]}` — checks in one segment disagree;
    * `{:check_mismatch, 0, seq}` — a check before any power cut shows a wrong clock;
    * `{:gap_in_seq, from, to}` — events between these seqs have not arrived.
  """
  @spec anomalies([map()]) :: [tuple()]
  def anomalies(events) do
    segs = segments(events)

    segment_anomalies =
      Enum.flat_map(segs, fn {index, segment} ->
        checks = checks(segment)
        offsets = Enum.map(checks, &check_offset/1)

        cond do
          index > 0 and checks == [] ->
            [{:unverified_segment, index, hd(segment).seq}]

          index == 0 and Enum.any?(offsets, &(abs(&1) > @tolerance_us)) ->
            [{:check_mismatch, 0, hd(checks).seq}]

          index > 0 and spread(offsets) > @tolerance_us ->
            [{:inconsistent_checks, index, Enum.map(checks, & &1.seq)}]

          true ->
            []
        end
      end)

    gaps =
      segs
      |> Enum.flat_map(fn {_, segment} -> Enum.map(segment, & &1.seq) end)
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.filter(fn [a, b] -> b - a > 1 end)
      |> Enum.map(fn [a, b] -> {:gap_in_seq, a, b} end)

    segment_anomalies ++ gaps
  end

  # -- internals --------------------------------------------------------------

  defp segments(events) do
    events
    |> Enum.uniq_by(& &1.seq)
    |> Enum.sort_by(& &1.seq)
    |> Enum.chunk_while(
      {0, []},
      fn
        %{type: :power_on} = e, {i, []} when i == 0 -> {:cont, {1, [e]}}
        %{type: :power_on} = e, {i, acc} -> {:cont, {i, Enum.reverse(acc)}, {i + 1, [e]}}
        e, {i, acc} -> {:cont, {i, [e | acc]}}
      end,
      fn
        {_, []} -> {:cont, {0, []}}
        {i, acc} -> {:cont, {i, Enum.reverse(acc)}, {i, []}}
      end
    )
    |> Enum.reject(fn {_, segment} -> segment == [] end)
  end

  defp segment_offset(0, _segment), do: {0, :exact}

  defp segment_offset(_index, segment) do
    case checks(segment) do
      [] -> {nil, :unverified}
      [first | _] -> {check_offset(first), :corrected}
    end
  end

  defp checks(segment), do: Enum.filter(segment, &(&1.type == :clock_check))

  defp check_offset(check), do: DateTime.diff(check.true_time, check.clock, :microsecond)

  defp spread([]), do: 0
  defp spread(offsets), do: Enum.max(offsets) - Enum.min(offsets)
end
