defmodule Pigeon.Club.RawEvent do
  @moduledoc """
  Every accepted protocol event, as received. The unique `idempotency_key`
  is what makes `POST /events` idempotent: a retried event collides here
  and nothing else is written.
  """
  use Ash.Resource,
    otp_app: :pigeon,
    domain: Pigeon.Club,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "raw_events"
    repo Pigeon.Repo

    custom_indexes do
      index [:received_at]
      index [:timer_id]
      index [:race_id]
    end
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:idempotency_key, :type, :payload, :timer_id, :race_id]
    end

    update :count_duplicate do
      description "A retry of this event arrived; it changed nothing."
      require_atomic? true
      change atomic_update(:duplicate_count, expr(duplicate_count + 1))
      change set_attribute(:last_duplicate_at, &DateTime.utc_now/0)
    end

    update :count_conflict do
      description """
      An event with this key but different content arrived. The first
      version still wins; the conflicting one is kept for the journal.
      """

      require_atomic? true
      argument :payload, :map, allow_nil?: false
      change atomic_update(:duplicate_count, expr(duplicate_count + 1))
      change atomic_update(:conflict_count, expr(conflict_count + 1))
      change set_attribute(:last_duplicate_at, &DateTime.utc_now/0)
      change set_attribute(:last_conflict_payload, arg(:payload))
    end

    read :journal do
      description "Newest first, filtered, keyset-paginated (spec 014)."
      argument :type, :string
      argument :timer_id, :string
      argument :race_id, :string
      argument :newer_than, :utc_datetime_usec

      filter expr(is_nil(^arg(:type)) or type == ^arg(:type))
      filter expr(is_nil(^arg(:timer_id)) or timer_id == ^arg(:timer_id))
      filter expr(is_nil(^arg(:race_id)) or race_id == ^arg(:race_id))
      filter expr(is_nil(^arg(:newer_than)) or received_at > ^arg(:newer_than))

      prepare build(sort: [received_at: :desc, id: :desc])
      pagination keyset?: true, default_limit: 50, max_page_size: 1000, required?: false
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :idempotency_key, :string, allow_nil?: false, public?: true
    attribute :type, :string, allow_nil?: false, public?: true
    attribute :payload, :map, allow_nil?: false, public?: true
    # copied from the payload for the journal filters
    attribute :timer_id, :string, public?: true
    attribute :race_id, :string, public?: true
    attribute :duplicate_count, :integer, allow_nil?: false, default: 0, public?: true
    attribute :last_duplicate_at, :utc_datetime_usec, public?: true
    # retries whose content differed from the stored event
    attribute :conflict_count, :integer, allow_nil?: false, default: 0, public?: true
    attribute :last_conflict_payload, :map, public?: true
    create_timestamp :received_at
  end

  identities do
    identity :unique_idempotency_key, [:idempotency_key]
  end
end
