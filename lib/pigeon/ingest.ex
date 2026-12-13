defmodule Pigeon.Ingest do
  @moduledoc """
  Accepts one protocol event (spec 004).

  Order of work inside one transaction:

    1. `RawEvent` with a unique idempotency key. A retried event collides
       here: the transaction is rolled back and the event is reported as a
       duplicate. No fact changes, so the first version wins; only the
       stored event's retry counter is increased for the journal (spec 014).
    2. The typed fact (`Race` + entries, `TimerEvent`, `RingReplacement`).

  After commit, subscribers are notified through `Pigeon.Ingest.Notify`.
  """
  require Logger

  alias Pigeon.Club
  alias Pigeon.Club.ResultCache
  alias Pigeon.Ingest.{Notify, Validate}
  alias Pigeon.Repo

  @type result :: {:ok, :accepted | :duplicate} | {:error, [String.t()]}

  @spec ingest(map()) :: result()
  def ingest(event) do
    with {:ok, type, attrs} <- Validate.validate(event) do
      store(idempotency_key(type, attrs), type, attrs, event)
    end
  end

  defp store(key, type, attrs, event) do
    case Repo.transaction(fn -> write(key, type, attrs, event) end) do
      {:ok, :accepted} ->
        # before answering, so the sender's next read sees this event
        ResultCache.invalidate()
        Notify.broadcast(type, attrs)
        {:ok, :accepted}

      {:error, reason} ->
        not_written(reason, key, type, attrs, event)
    end
  end

  @doc "Key that identifies one protocol event across retries."
  @spec idempotency_key(atom(), map()) :: String.t()
  def idempotency_key(:race, %{race_id: id}), do: "race:" <> Jason.encode!([id])

  def idempotency_key(:ring_replaced, %{old_ring: old, new_ring: new}),
    do: "ring_replaced:" <> Jason.encode!([old, new])

  def idempotency_key(_timer_event, %{timer_id: timer, seq: seq}),
    do: "timer:" <> Jason.encode!([timer, seq])

  defp write(key, type, attrs, event) do
    raw = %{
      idempotency_key: key,
      type: Atom.to_string(type),
      payload: event,
      timer_id: attrs[:timer_id],
      race_id: attrs[:race_id]
    }

    with {:ok, _} <- Club.record_raw_event(raw),
         {:ok, _} <- create(type, attrs) do
      :accepted
    else
      {:error, error} -> Repo.rollback(error)
    end
  end

  defp create(:race, attrs), do: Club.ingest_race(attrs)
  defp create(:ring_replaced, attrs), do: Club.ingest_ring_replacement(attrs)
  defp create(_timer_event, attrs), do: Club.ingest_timer_event(attrs)

  # Ash rolls the transaction back itself on any failed action. A unique
  # violation on the raw event waits for the competing transaction, so if
  # the key exists now this event is a duplicate (a retry or a concurrent
  # copy).
  defp not_written(reason, key, type, attrs, event) do
    if raw_event_exists?(key) do
      count_duplicate(key, type, attrs, event)
      {:ok, :duplicate}
    else
      rejected!(reason)
    end
  end

  # The journal shows how often an event was retried and whether a retry
  # differed from the stored version (spec 014). Counting is best effort: the
  # event was already handled, so a failure here must not turn a duplicate
  # into an error for the sender.
  defp count_duplicate(key, type, attrs, event) do
    with {:ok, %{} = raw} <- Club.get_raw_event(key),
         {:ok, _} <- record_retry(raw, event) do
      Notify.broadcast_duplicate(key, type, attrs)
    end
  end

  defp record_retry(%{payload: payload} = raw, event) when payload == event,
    do: Club.count_duplicate(raw)

  defp record_retry(raw, event) do
    Logger.warning(
      "ingest: #{raw.idempotency_key} retried with different content; first version kept"
    )

    Club.count_conflict(raw, event)
  end

  defp raw_event_exists?(key) do
    require Ash.Query

    Pigeon.Club.RawEvent
    |> Ash.Query.filter(idempotency_key == ^key)
    |> Ash.exists?()
  end

  # Validation problems become a 422; anything else (database down, bug)
  # is raised and answered with a 5xx, so the sender retries.
  defp rejected!(reason) do
    errors = if is_struct(reason, Ash.Changeset), do: reason.errors, else: reason

    case Ash.Error.to_error_class(errors) do
      %Ash.Error.Invalid{errors: errors} -> {:error, Enum.map(errors, &Exception.message/1)}
      error -> raise error
    end
  end
end
