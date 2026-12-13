defmodule Pigeon.Scoring.TimelineTest do
  use ExUnit.Case, async: true

  import Pigeon.ScoringFixtures

  alias Pigeon.Scoring
  alias Pigeon.Scoring.Timeline

  @events [
    arrival("T1", 1, "UA-1", t("06:00")),
    power_on("T1", 2, reset("00:00")),
    arrival("T1", 3, "UA-1", reset("01:00")),
    check("T1", 4, reset("03:00"), t("11:00")),
    power_on("T1", 7, reset("00:00")),
    arrival("T1", 8, "UA-1", reset("00:30"))
  ]

  test "events in seq order with segments, offsets and gaps" do
    tl = Timeline.build("T1", Enum.shuffle(@events ++ @events))

    assert Enum.map(tl.events, & &1.seq) == [1, 2, 3, 4, 7, 8]
    assert Enum.map(tl.events, & &1.segment) == [0, 1, 1, 1, 2, 2]
    assert Enum.find(tl.events, &(&1.seq == 3)).true_time == t("09:00")
    assert Enum.find(tl.events, &(&1.seq == 4)).gap_after == {5, 6}

    assert [
             %{index: 0, status: :exact, offset_us: 0},
             %{index: 1, status: :corrected, check_seq: 4, first_seq: 2, last_seq: 4},
             %{index: 2, status: :unverified, offset_us: nil}
           ] = tl.segments

    assert {:gap_in_seq, 4, 7} in tl.anomalies
    assert {:unverified_segment, 2, 7} in tl.anomalies
    assert tl.power_cuts == 2
    assert tl.arrivals == 3
  end

  test "true times agree with the race results" do
    b = bundle(events: @events)
    tl = Timeline.build("T1", @events)

    [%{arrivals: arrivals}] =
      Enum.filter(Scoring.results(b).ranked ++ Scoring.results(b).unranked, &(&1.ring == "UA-1"))

    for a <- arrivals do
      row = Enum.find(tl.events, &(&1.seq == a.seq))

      assert {row.true_time, row.status, row.offset_us} ==
               {a.true_time, a.clock_status, a.offset_us}
    end
  end

  test "silence" do
    tl = %{last_received_at: ~U[2026-06-01 10:00:00Z]}
    refute Timeline.silent?(tl, ~U[2026-06-01 10:20:00Z], 1800)
    assert Timeline.silent?(tl, ~U[2026-06-01 10:31:00Z], 1800)
    refute Timeline.silent?(%{last_received_at: nil}, ~U[2026-06-01 10:31:00Z], 1800)
  end
end
