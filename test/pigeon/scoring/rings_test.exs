defmodule Pigeon.Scoring.RingsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Pigeon.ScoringFixtures, only: [shuffle_dup: 2]
  alias Pigeon.Scoring.Rings

  defp rep(pairs), do: Enum.map(pairs, fn {o, n} -> %{old_ring: o, new_ring: n} end)

  defp resolve(pairs, ring, entered),
    do: Rings.resolve(Rings.build(rep(pairs)), ring, MapSet.new(entered))

  test "an entered ring resolves to itself" do
    assert resolve([], "A", ["A"]) == {:ok, "A"}
  end

  test "a replacement ring resolves to the entered ring" do
    assert resolve([{"A", "B"}], "B", ["A"]) == {:ok, "A"}
  end

  test "chains are followed" do
    assert resolve([{"A", "B"}, {"B", "C"}], "C", ["A"]) == {:ok, "A"}
  end

  test "a forgotten replacement leaves the ring unknown" do
    assert resolve([], "B", ["A"]) == {:error, :not_entered}
  end

  test "cycles and ambiguous replacements do not loop or guess" do
    assert resolve([{"B", "C"}, {"C", "B"}], "C", ["A"]) == {:error, :cycle}
    assert resolve([{"A", "X"}, {"B", "X"}], "X", ["A", "B"]) == {:error, :ambiguous}
  end

  test "a ring that is both entered and a replacement of another entered bird is a conflict" do
    graph = Rings.build(rep([{"A", "B"}]))
    assert Rings.resolve_entry(graph, "B", MapSet.new(["A", "B"])) == {:error, :ring_conflict}
    assert Rings.resolve_entry(graph, "A", MapSet.new(["A", "B"])) == {:ok, "A"}
  end

  test "branching replacements are reported" do
    assert Rings.anomalies(rep([{"A", "B"}, {"A", "C"}])) == [{:branching, "A", ["B", "C"]}]
  end

  property "order and duplicates of replacements do not matter" do
    pairs = rep([{"A", "B"}, {"B", "C"}, {"D", "E"}])

    check all(seed <- integer(1..1_000_000)) do
      graph = Rings.build(shuffle_dup(pairs, seed))
      entered = MapSet.new(["A", "D"])
      assert Rings.resolve(graph, "C", entered) == {:ok, "A"}
      assert Rings.resolve(graph, "E", entered) == {:ok, "D"}
    end
  end

  test "chain lists every ring from the arrival back to the entry" do
    graph = Rings.build([%{old_ring: "A", new_ring: "B"}, %{old_ring: "B", new_ring: "C"}])
    assert Rings.chain(graph, "C", "A") == ["C", "B", "A"]
    assert Rings.chain(graph, "A", "A") == ["A"]
  end

  test "anomalies: branching, merge and cycle" do
    assert Rings.anomalies(rep([{"A", "B"}, {"C", "B"}])) == [{:merge, "B", ["A", "C"]}]

    assert Rings.anomalies(rep([{"P", "Q"}, {"Q", "R"}, {"R", "P"}])) == [
             {:cycle, ["P", "Q", "R"]}
           ]

    assert Rings.anomalies(rep([{"A", "B"}, {"B", "C"}])) == []
  end
end
