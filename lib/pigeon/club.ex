defmodule Pigeon.Club do
  @moduledoc """
  Ash domain of the pigeon club: facts received from the event protocol
  (races, entries, timer events, ring replacements) and the raw event log.

  Facts are stored exactly as they arrive; nothing is derived on write.
  Results are computed on read by `Pigeon.Scoring`.
  """
  use Ash.Domain, otp_app: :pigeon

  resources do
    resource Pigeon.Club.RawEvent do
      define :record_raw_event, action: :create
      define :list_raw_events, action: :read
      define :raw_event_journal, action: :journal
      define :get_raw_event, action: :read, get_by: [:idempotency_key], not_found_error?: false
      define :count_duplicate, action: :count_duplicate
      define :count_conflict, action: :count_conflict, args: [:payload]
    end

    resource Pigeon.Club.Race do
      define :ingest_race, action: :ingest
      define :get_race, action: :read, get_by: [:race_id], not_found_error?: false
      define :list_races, action: :read
      define :race_results, action: :results, args: [:race_id]
    end

    resource Pigeon.Club.Entry

    resource Pigeon.Club.TimerEvent do
      define :ingest_timer_event, action: :ingest
      define :timer_events_for_race, action: :for_race, args: [:race_id]
      define :timer_events_for_timers, action: :for_timers, args: [:timer_ids]
      define :list_timer_events, action: :read
    end

    resource Pigeon.Club.RingReplacement do
      define :ingest_ring_replacement, action: :ingest
      define :list_ring_replacements, action: :read
    end
  end

  @doc "How many distinct events the journal holds (retries are not rows)."
  def count_raw_events!, do: Ash.count!(Pigeon.Club.RawEvent)
end
