defmodule Pigeon.Ingest.Notify do
  @moduledoc """
  PubSub notifications about accepted events. Topics:

    * `"events"` — every event;
    * `"races"` — anything that may change any race's results (a ring
      replacement or a clock event can affect races already shown);
    * `"race:<race_id>"` — a race or an arrival for it;
    * `"timer:<timer_id>"` — a timer event.

  Message: `{:event_ingested, %{type: atom, race_id: id | nil, timer_id: id | nil}}`.
  """
  @pubsub Pigeon.PubSub

  def subscribe(topic), do: Phoenix.PubSub.subscribe(@pubsub, topic)

  @spec broadcast(atom(), map()) :: :ok
  def broadcast(type, attrs) do
    info = %{type: type, race_id: attrs[:race_id], timer_id: attrs[:timer_id]}
    message = {:event_ingested, info}

    ["events", "races"]
    |> maybe_add(info.race_id, &"race:#{&1}")
    |> maybe_add(info.timer_id, &"timer:#{&1}")
    |> Enum.each(&Phoenix.PubSub.broadcast(@pubsub, &1, message))
  end

  @doc """
  A retry of an event already stored: only the journal cares, results do not
  change, so only the `events` topic gets `{:event_duplicate, info}`.
  """
  def broadcast_duplicate(key, type, attrs) do
    info = %{key: key, type: type, race_id: attrs[:race_id], timer_id: attrs[:timer_id]}
    Phoenix.PubSub.broadcast(@pubsub, "events", {:event_duplicate, info})
  end

  defp maybe_add(topics, nil, _), do: topics
  defp maybe_add(topics, id, fun), do: topics ++ [fun.(id)]
end
