defmodule Pigeon.Club.TimerEvent do
  @moduledoc """
  An event sent by a loft timer: `arrival`, `power_on` or `clock_check`.

  All three share one table because they share one key space:
  `timer_id + seq` is unique per timer event whatever its type, and clock
  correction needs a timer's events of every type ordered by `seq`.
  `clock` is the timer's own clock, not the true time.
  """
  use Ash.Resource,
    otp_app: :pigeon,
    domain: Pigeon.Club,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "timer_events"
    repo Pigeon.Repo

    custom_indexes do
      index [:race_id]
    end
  end

  actions do
    defaults [:read]

    create :ingest do
      accept [:type, :timer_id, :seq, :clock, :race_id, :ring, :true_time]
    end

    read :for_race do
      argument :race_id, :string, allow_nil?: false
      filter expr(race_id == ^arg(:race_id))
    end

    read :for_timers do
      argument :timer_ids, {:array, :string}, allow_nil?: false
      filter expr(timer_id in ^arg(:timer_ids))
    end
  end

  validations do
    validate present([:race_id, :ring]), where: attribute_equals(:type, :arrival)
    validate present(:true_time), where: attribute_equals(:type, :clock_check)
  end

  attributes do
    uuid_primary_key :id

    attribute :type, :atom,
      allow_nil?: false,
      public?: true,
      constraints: [one_of: [:arrival, :power_on, :clock_check]]

    attribute :timer_id, :string, allow_nil?: false, public?: true
    attribute :seq, :integer, allow_nil?: false, public?: true, constraints: [min: 0]
    attribute :clock, :utc_datetime_usec, allow_nil?: false, public?: true
    # arrival only
    attribute :race_id, :string, public?: true
    attribute :ring, :string, public?: true
    # clock_check only
    attribute :true_time, :utc_datetime_usec, public?: true
    create_timestamp :inserted_at
  end

  identities do
    identity :unique_timer_seq, [:timer_id, :seq]
  end
end
