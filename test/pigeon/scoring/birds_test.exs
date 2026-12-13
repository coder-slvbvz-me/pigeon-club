defmodule Pigeon.Scoring.BirdsTest do
  use ExUnit.Case, async: true

  alias Pigeon.Scoring.{Birds, Result, Rings}

  # long after every race in these tests: all races are over
  @later ~U[2027-01-01 00:00:00Z]

  defp ranked(ring, place, speed, arrived_ring \\ nil),
    do: %{
      ring: ring,
      loft_id: "L1",
      place: place,
      speed: Decimal.new(speed),
      arrival: %{ring: arrived_ring || ring}
    }

  defp unranked(ring, reason), do: %{ring: ring, loft_id: "L1", reason: reason}

  defp race(n, ranked, unranked \\ []),
    do: %Result{
      race_id: "R#{n}",
      release_at: DateTime.add(~U[2026-05-01 07:00:00Z], n * 7, :day),
      ranked: ranked,
      unranked: unranked
    }

  test "root follows replacements back to the first ring and stops on branches and cycles" do
    g = Rings.build([%{old_ring: "A", new_ring: "B"}, %{old_ring: "B", new_ring: "C"}])
    assert Rings.root(g, "C") == "A"
    assert Rings.root(g, "A") == "A"

    branch = Rings.build([%{old_ring: "X", new_ring: "Z"}, %{old_ring: "Y", new_ring: "Z"}])
    assert Rings.root(branch, "Z") == "Z"

    cycle = Rings.build([%{old_ring: "P", new_ring: "Q"}, %{old_ring: "Q", new_ring: "P"}])
    assert Rings.root(cycle, "P") in ["P", "Q"]
  end

  test "a replaced ring keeps one history" do
    results = [
      race(1, [ranked("A", 1, "1000.00")]),
      race(2, [ranked("A", 2, "900.00", "B")]),
      race(3, [ranked("B", 1, "1100.00")])
    ]

    assert [bird] = Birds.build(results, [%{old_ring: "A", new_ring: "B"}], @later)
    assert bird.ring == "A"
    assert bird.rings == ["A", "B"]
    assert bird.start_count == 3
    assert Enum.map(bird.starts, & &1.race_id) == ["R1", "R2", "R3"]
    assert Birds.find([bird], "B") == bird
  end

  test "season metrics; an unchecked clock is not the bird's fault" do
    results = [
      race(1, [ranked("A", 1, "1000.00")]),
      race(2, [ranked("A", 3, "900.00")]),
      race(3, [], [unranked("A", :no_arrival)]),
      race(4, [], [unranked("A", :unverified_clock)]),
      race(5, [ranked("A", 2, "1200.00")])
    ]

    [a] = Birds.build(results, [], @later)

    assert {a.start_count, a.judged, a.arrived, a.lost} == {5, 4, 3, 1}
    assert Decimal.equal?(a.reliability, "0.75")
    assert Decimal.equal?(a.lost_share, "0.25")
    assert Decimal.equal?(a.avg_speed, "1033.33")
    assert Decimal.equal?(a.median_speed, "1000.00")
    assert Decimal.equal?(a.avg_place, "2.0")
  end

  test "ranking needs enough judged starts; lost list orders by share" do
    results = [
      race(1, [ranked("A", 1, "1000"), ranked("B", 2, "900")], [unranked("C", :no_arrival)]),
      race(2, [ranked("A", 1, "1000")], [unranked("B", :no_arrival), unranked("C", :no_arrival)]),
      race(3, [ranked("A", 1, "1000"), ranked("B", 2, "900")], [unranked("C", :unverified_clock)])
    ]

    birds = Birds.build(results, [], @later)

    assert Enum.map(Birds.reliability_ranking(birds), & &1.ring) == ["A", "B"]
    refute Enum.any?(Birds.reliability_ranking(birds), &(&1.ring == "C"))
    assert Enum.map(Birds.most_lost(birds), & &1.ring) == ["C", "B"]
    assert Birds.min_judged() == 3
  end

  test "median of an even number of speeds" do
    [a] =
      Birds.build(
        [race(1, [ranked("A", 1, "1000")]), race(2, [ranked("A", 1, "1001")])],
        [],
        @later
      )

    assert Decimal.equal?(a.median_speed, "1000.50")
  end

  test "the latest race, less than a day after release: no arrival yet is not a loss" do
    results = [
      race(1, [ranked("A", 1, "1000")], [unranked("B", :no_arrival)]),
      race(2, [ranked("A", 1, "1000")], [unranked("B", :no_arrival)])
    ]

    release2 = Enum.at(results, 1).release_at
    during = DateTime.add(release2, 5, :hour)
    after_day = DateTime.add(release2, 25, :hour)

    assert Birds.open_race(results, during) == "R2"
    assert Birds.open_race(results, after_day) == nil

    b = Birds.find(Birds.build(results, [], during), "B")
    assert Enum.map(b.starts, & &1.status) == [:no_arrival, :in_flight]
    assert {b.judged, b.lost} == {1, 1}

    b = Birds.find(Birds.build(results, [], after_day), "B")
    assert {b.judged, b.lost} == {2, 2}
  end
end
