defmodule Pigeon.Club.RingReplacement do
  @moduledoc "An owner's report that a bird lost `old_ring` and now wears `new_ring`."
  use Ash.Resource,
    otp_app: :pigeon,
    domain: Pigeon.Club,
    data_layer: AshPostgres.DataLayer

  postgres do
    table "ring_replacements"
    repo Pigeon.Repo
  end

  actions do
    defaults [:read]

    create :ingest do
      accept [:old_ring, :new_ring]
    end
  end

  attributes do
    uuid_primary_key :id
    attribute :old_ring, :string, allow_nil?: false, public?: true
    attribute :new_ring, :string, allow_nil?: false, public?: true
    create_timestamp :inserted_at
  end

  identities do
    identity :unique_replacement, [:old_ring, :new_ring]
  end
end
