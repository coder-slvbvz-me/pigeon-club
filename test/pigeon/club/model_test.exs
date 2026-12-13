defmodule Pigeon.Club.ModelTest do
  use Pigeon.DataCase, async: false

  alias Pigeon.Club
  alias Pigeon.Club.Bundle

  @release ~U[2026-06-01 07:00:00.000000Z]

  defp race(attrs \\ %{}) do
    Map.merge(
      %{
        race_id: "R1",
        release_at: @release,
        distances_m: %{"L1" => 100_000},
        entries: [%{ring: "UA-1", loft_id: "L1"}, %{ring: "UA-2", loft_id: "L1"}]
      },
      attrs
    )
  end

  describe "Race" do
    test "is created together with its entries" do
      assert {:ok, _} = Club.ingest_race(race())
      {:ok, race} = Club.get_race("R1", load: [:entries])
      assert race.entries |> Enum.map(& &1.ring) |> Enum.sort() == ["UA-1", "UA-2"]
    end

    test "a second race with the same race_id is rejected by the database" do
      assert {:ok, _} = Club.ingest_race(race())
      assert {:error, %Ash.Error.Invalid{}} = Club.ingest_race(race())
    end

    test "the same ring twice in one race is rejected" do
      entries = [%{ring: "UA-1", loft_id: "L1"}, %{ring: "UA-1", loft_id: "L1"}]
      assert {:error, _} = Club.ingest_race(race(%{entries: entries}))
    end
  end

  describe "TimerEvent" do
    defp arrival(seq),
      do: %{
        type: :arrival,
        timer_id: "T1",
        seq: seq,
        clock: @release,
        race_id: "R1",
        ring: "UA-1"
      }

    test "timer_id + seq is unique across event types" do
      assert {:ok, _} = Club.ingest_timer_event(arrival(1))

      assert {:error, %Ash.Error.Invalid{}} =
               Club.ingest_timer_event(%{
                 type: :power_on,
                 timer_id: "T1",
                 seq: 1,
                 clock: @release
               })
    end

    test "arrival requires race_id and ring" do
      assert {:error, _} =
               Club.ingest_timer_event(%{type: :arrival, timer_id: "T1", seq: 1, clock: @release})
    end

    test "clock_check requires true_time" do
      assert {:error, _} =
               Club.ingest_timer_event(%{
                 type: :clock_check,
                 timer_id: "T1",
                 seq: 1,
                 clock: @release
               })
    end

    test "unknown type is rejected" do
      assert {:error, _} =
               Club.ingest_timer_event(%{type: :landing, timer_id: "T1", seq: 1, clock: @release})
    end
  end

  test "RingReplacement pair is unique" do
    assert {:ok, _} = Club.ingest_ring_replacement(%{old_ring: "A", new_ring: "B"})
    assert {:error, _} = Club.ingest_ring_replacement(%{old_ring: "A", new_ring: "B"})
  end

  test "RawEvent idempotency_key is unique" do
    raw = %{idempotency_key: "k", type: "race", payload: %{}}
    assert {:ok, _} = Club.record_raw_event(raw)
    assert {:error, _} = Club.record_raw_event(raw)
  end

  describe "Bundle.load/1" do
    test "returns not_found for an unknown race" do
      assert Bundle.load("nope") == {:error, :not_found}
    end

    test "collects the race, entries, whole history of involved timers and replacements" do
      {:ok, _} = Club.ingest_race(race())
      {:ok, _} = Club.ingest_timer_event(arrival(2))

      {:ok, _} =
        Club.ingest_timer_event(%{type: :power_on, timer_id: "T1", seq: 1, clock: @release})

      # another timer that never reported for this race
      {:ok, _} =
        Club.ingest_timer_event(%{type: :power_on, timer_id: "T9", seq: 1, clock: @release})

      {:ok, _} = Club.ingest_ring_replacement(%{old_ring: "UA-1", new_ring: "UA-9"})

      {:ok, bundle} = Bundle.load("R1")

      assert bundle.race.race_id == "R1"
      assert bundle.race.distances_m == %{"L1" => 100_000}
      assert length(bundle.entries) == 2
      assert bundle.timer_events |> Enum.map(& &1.seq) |> Enum.sort() == [1, 2]
      assert Enum.all?(bundle.timer_events, &(&1.timer_id == "T1"))
      assert bundle.ring_replacements == [%{old_ring: "UA-1", new_ring: "UA-9"}]
    end
  end
end
