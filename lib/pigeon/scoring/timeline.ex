defmodule Pigeon.Scoring.Timeline do
  @moduledoc """
  The history of one timer for spec 012: every event in `seq` order with the
  true time `Pigeon.Scoring.Clock` derives for it, the clock segments between
  power cuts and the anomalies. Uses the same `Clock.resolve/1` as the race
  results, so what the page shows is what the results use.

  Pure: events are plain maps (`seq`, `type`, `clock`, `true_time`,
  `race_id`, `ring`, `inserted_at`).
  """

  alias Pigeon.Scoring.Clock

  @type t :: %{
          timer_id: String.t(),
          events: [map()],
          segments: [map()],
          anomalies: [tuple()],
          last_received_at: DateTime.t() | nil,
          power_cuts: non_neg_integer(),
          arrivals: non_neg_integer()
        }

  @spec build(String.t(), [map()]) :: t()
  def build(timer_id, events) do
    events = events |> Enum.uniq_by(& &1.seq) |> Enum.sort_by(& &1.seq)
    clock = Clock.resolve(events)

    rows =
      events
      |> Enum.chunk_every(2, 1)
      |> Enum.map(fn
        [e, next] -> {e, if(next.seq - e.seq > 1, do: {e.seq + 1, next.seq - 1})}
        [e] -> {e, nil}
      end)
      |> Enum.map(fn {e, gap_after} ->
        c = clock[e.seq]

        %{
          seq: e.seq,
          type: e.type,
          clock: e.clock,
          true_time: c.true_time,
          check_true_time: if(e.type == :clock_check, do: e.true_time),
          race_id: e.race_id,
          ring: e.ring,
          segment: c.segment,
          status: c.status,
          offset_us: c.offset_us,
          received_at: Map.get(e, :inserted_at),
          gap_after: gap_after
        }
      end)

    segments =
      rows
      |> Enum.chunk_by(& &1.segment)
      |> Enum.map(fn [first | _] = seg ->
        c = clock[first.seq]

        %{
          index: first.segment,
          first_seq: first.seq,
          last_seq: List.last(seg).seq,
          status: c.status,
          offset_us: c.offset_us,
          check_seq: c.check_seq,
          events: length(seg)
        }
      end)

    %{
      timer_id: timer_id,
      events: rows,
      segments: segments,
      anomalies: Clock.anomalies(events),
      last_received_at:
        rows |> Enum.map(& &1.received_at) |> Enum.reject(&is_nil/1) |> max_time(),
      power_cuts: Enum.count(rows, &(&1.type == :power_on)),
      arrivals: Enum.count(rows, &(&1.type == :arrival))
    }
  end

  @doc "Whether the timer sent nothing for longer than `silence_s` seconds before `now`."
  @spec silent?(t(), DateTime.t(), non_neg_integer()) :: boolean()
  def silent?(%{last_received_at: nil}, _now, _silence_s), do: false

  def silent?(%{last_received_at: last}, now, silence_s),
    do: DateTime.diff(now, last, :second) > silence_s

  defp max_time([]), do: nil
  defp max_time(times), do: Enum.max(times, DateTime)
end
