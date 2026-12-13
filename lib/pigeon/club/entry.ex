defmodule Pigeon.Club.Entry do
  @moduledoc "A bird entered into a race: the ring it was entered with and its loft."
  use Ash.Resource,
    otp_app: :pigeon,
    domain: Pigeon.Club,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "entries"
    repo Pigeon.Repo
  end

  actions do
    defaults [:read, create: [:ring, :loft_id]]
  end

  attributes do
    uuid_primary_key :id
    attribute :ring, :string, allow_nil?: false, public?: true
    attribute :loft_id, :string, allow_nil?: false, public?: true
  end

  relationships do
    belongs_to :race, Pigeon.Club.Race do
      source_attribute :race_id
      destination_attribute :race_id
      attribute_type :string
      allow_nil? false
      public? true
    end
  end

  identities do
    identity :unique_ring_per_race, [:race_id, :ring]
  end
end
