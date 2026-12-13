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
  end

  actions do
    defaults [:read]

    create :create do
      primary? true
      accept [:idempotency_key, :type, :payload]
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :idempotency_key, :string, allow_nil?: false, public?: true
    attribute :type, :string, allow_nil?: false, public?: true
    attribute :payload, :map, allow_nil?: false, public?: true
    create_timestamp :received_at
  end

  identities do
    identity :unique_idempotency_key, [:idempotency_key]
  end
end
