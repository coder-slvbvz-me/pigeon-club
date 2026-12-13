defmodule Pigeon.Club.Timers do
  @moduledoc """
  Timers for the UI (spec 012): loads timer events through `Pigeon.Club`
  and hands them to the pure `Pigeon.Scoring.Timeline`.
  """

  alias Pigeon.Scoring.Timeline

  @doc "Every timer that sent an event, with its timeline, ordered by `timer_id`."
  @spec list() :: [Timeline.t()]
  def list do
    Pigeon.Club.list_timer_events!()
    |> Enum.group_by(& &1.timer_id)
    |> Enum.map(fn {id, events} -> Timeline.build(id, events) end)
    |> Enum.sort_by(& &1.timer_id)
  end

  @doc "One timer's timeline, or `nil` when it never sent anything."
  @spec get(String.t()) :: Timeline.t() | nil
  def get(timer_id) do
    case Pigeon.Club.timer_events_for_timers!([timer_id]) do
      [] -> nil
      events -> Timeline.build(timer_id, events)
    end
  end

  @doc "How long a timer may stay quiet before the UI says so (seconds)."
  def silence_s, do: Application.get_env(:pigeon, :timer_silence_s, 30 * 60)
end
