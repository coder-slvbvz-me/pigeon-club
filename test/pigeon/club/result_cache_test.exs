defmodule Pigeon.Club.ResultCacheTest do
  use Pigeon.DataCase, async: false

  alias Pigeon.Club.ResultCache

  setup do
    Application.put_env(:pigeon, :results_cache, true)
    ResultCache.invalidate()

    on_exit(fn ->
      ResultCache.invalidate()
      Application.put_env(:pigeon, :results_cache, false)
    end)
  end

  test "serves the stored value until an invalidation" do
    assert ResultCache.fetch("R1", fn -> :first end) == :first
    assert ResultCache.fetch("R1", fn -> :second end) == :first
    assert ResultCache.fetch("R2", fn -> :other end) == :other

    ResultCache.invalidate()
    assert ResultCache.fetch("R1", fn -> :second end) == :second
  end

  test "a value computed across an invalidation is not served afterwards" do
    assert ResultCache.fetch("R1", fn ->
             # an event is accepted while this result is being computed
             ResultCache.invalidate()
             :stale
           end) == :stale

    assert ResultCache.fetch("R1", fn -> :fresh end) == :fresh
  end

  test "an accepted event invalidates race results before the 202" do
    race = %{
      "type" => "race",
      "race_id" => "R1",
      "release_at" => "2026-06-01T07:00:00Z",
      "entries" => [%{"ring" => "UA-1", "loft_id" => "L1"}],
      "distances_m" => %{"L1" => 120_000}
    }

    {:ok, :accepted} = Pigeon.Ingest.ingest(race)
    assert Pigeon.Club.race_results!("R1").ranked == []

    {:ok, :accepted} =
      Pigeon.Ingest.ingest(%{
        "type" => "arrival",
        "timer_id" => "T1",
        "seq" => 1,
        "race_id" => "R1",
        "ring" => "UA-1",
        "clock" => "2026-06-01T09:00:00Z"
      })

    assert [%{ring: "UA-1"}] = Pigeon.Club.race_results!("R1").ranked
  end
end
