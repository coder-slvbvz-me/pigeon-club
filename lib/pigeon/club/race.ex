defmodule Pigeon.Club.Race do
  @moduledoc "A race announced by the club (`type: race`) with its entries."
  use Ash.Resource,
    otp_app: :pigeon,
    domain: Pigeon.Club,
    data_layer: AshPostgres.DataLayer

  alias Pigeon.Club.{Bundle, ResultCache}

  postgres do
    table "races"
    repo Pigeon.Repo
  end

  actions do
    defaults [:read]

    create :ingest do
      accept [:race_id, :release_at, :distances_m]
      argument :entries, {:array, :map}, allow_nil?: false
      change manage_relationship(:entries, type: :create)
    end

    action :results, :struct do
      description "Full scoring outcome of a race, or nil if the race is unknown."
      constraints instance_of: Pigeon.Scoring.Result
      allow_nil? true
      argument :race_id, :string, allow_nil?: false

      run fn input, _context ->
        race_id = input.arguments.race_id

        {:ok,
         ResultCache.fetch(race_id, fn ->
           case Bundle.load(race_id) do
             {:ok, bundle} -> Pigeon.Scoring.results(bundle)
             {:error, :not_found} -> nil
           end
         end)}
      end
    end
  end

  attributes do
    attribute :race_id, :string, primary_key?: true, allow_nil?: false, public?: true
    attribute :release_at, :utc_datetime_usec, allow_nil?: false, public?: true
    # loft_id => metres
    attribute :distances_m, :map, allow_nil?: false, public?: true
    create_timestamp :inserted_at
  end

  relationships do
    has_many :entries, Pigeon.Club.Entry do
      source_attribute :race_id
      destination_attribute :race_id
      public? true
    end
  end
end
