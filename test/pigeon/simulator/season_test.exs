defmodule Pigeon.Simulator.SeasonTest do
  use Pigeon.DataCase, async: false

  alias Pigeon.Simulator.Season

  test "the same seed gives the same season" do
    a = Season.generate(42)
    b = Season.generate(42)
    assert a.sends == b.sends
    assert a.expected == b.expected
    refute Season.generate(43).sends == a.sends
  end

  test "the default season exercises every fault" do
    season = Season.generate(42)
    types = season.sends |> Enum.map(& &1.event["type"]) |> MapSet.new()

    assert MapSet.equal?(types, MapSet.new(~w(race arrival power_on clock_check ring_replaced)))
    assert season.stats.duplicates > 0
    assert season.stats.power_cuts > season.stats.unchecked_cuts
    assert season.stats.unchecked_cuts > 0
    assert Enum.all?(Map.values(season.stats.ring_losses), &(&1 > 0))
    assert Enum.any?(season.races, &(&1.bursts != []))

    # sends are not in seq order for at least one timer (reordering)
    seqs =
      season.sends
      |> Enum.map(& &1.event)
      |> Enum.filter(&Map.has_key?(&1, "seq"))
      |> Enum.group_by(& &1["timer_id"], & &1["seq"])

    assert Enum.any?(seqs, fn {_, list} -> list != Enum.sort(list) end)
  end

  for seed <- [42, 7, 2026] do
    test "scoring agrees with the simulator's truth (seed #{seed})" do
      season = Season.generate(unquote(seed), races: 4)

      for send <- season.sends do
        assert {:ok, _} = Pigeon.Ingest.ingest(send.event)
      end

      for {race_id, expected} <- season.expected do
        actual =
          race_id
          |> Pigeon.Club.race_results!()
          |> Pigeon.Scoring.to_protocol()
          |> Jason.encode!()
          |> Jason.decode!()

        assert actual == expected, "race #{race_id}"
      end
    end
  end
end
