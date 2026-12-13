defmodule Pigeon.Scoring.ClockTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Pigeon.ScoringFixtures
  alias Pigeon.Scoring.Clock

  test "without power cuts the clock is the true time" do
    events = [arrival("T1", 1, "A", t("08:00")), arrival("T1", 2, "B", t("09:00"))]
    r = Clock.resolve(events)

    assert r[1] == %{
             true_time: t("08:00"),
             status: :exact,
             segment: 0,
             offset_us: 0,
             power_on_seq: nil,
             check_seq: nil
           }

    assert r[2].true_time == t("09:00")
    assert Clock.anomalies(events) == []
  end

  test "after a power cut the clock check gives the offset for the whole segment" do
    events = [
      arrival("T1", 1, "A", t("08:00")),
      power_on("T1", 2, reset("00:00")),
      # arrival before the check is corrected too: the clock rate is right
      arrival("T1", 3, "B", reset("01:30")),
      check("T1", 4, reset("02:00"), t("10:30")),
      arrival("T1", 5, "C", reset("02:15"))
    ]

    r = Clock.resolve(events)
    assert r[1].status == :exact

    assert Map.take(r[3], [:true_time, :status, :segment, :power_on_seq, :check_seq]) ==
             %{
               true_time: t("10:00"),
               status: :corrected,
               segment: 1,
               power_on_seq: 2,
               check_seq: 4
             }

    assert r[5].true_time == t("10:45")
    assert Clock.anomalies(events) == []
  end

  test "a segment without a clock check is unverified" do
    events = [power_on("T1", 1, reset("00:00")), arrival("T1", 2, "A", reset("01:00"))]
    r = Clock.resolve(events)

    assert r[2] == %{
             true_time: nil,
             status: :unverified,
             segment: 1,
             offset_us: nil,
             power_on_seq: 1,
             check_seq: nil
           }

    assert Clock.anomalies(events) == [{:unverified_segment, 1, 1}]
  end

  test "two power cuts: each segment uses its own check" do
    events = [
      power_on("T1", 1, reset("00:00")),
      check("T1", 2, reset("00:10"), t("07:10")),
      arrival("T1", 3, "A", reset("01:00")),
      power_on("T1", 4, reset("00:00")),
      arrival("T1", 5, "B", reset("00:30")),
      check("T1", 6, reset("05:00"), t("13:00"))
    ]

    r = Clock.resolve(events)
    assert r[3].true_time == t("08:00")
    assert r[5].true_time == t("08:30")
    assert r[5].segment == 2
  end

  test "disagreeing checks: the first one is used and the disagreement is reported" do
    events = [
      power_on("T1", 1, reset("00:00")),
      check("T1", 2, reset("01:00"), t("08:00")),
      arrival("T1", 3, "A", reset("02:00")),
      check("T1", 4, reset("03:00"), t("11:00"))
    ]

    assert Clock.resolve(events)[3].true_time == t("09:00")
    assert {:inconsistent_checks, 1, [2, 4]} in Clock.anomalies(events)
  end

  test "a check before any power cut that disagrees is reported, times stay exact" do
    events = [arrival("T1", 1, "A", t("08:00")), check("T1", 2, t("08:30"), t("09:30"))]
    assert Clock.resolve(events)[1].true_time == t("08:00")
    assert Clock.anomalies(events) == [{:check_mismatch, 0, 2}]
  end

  test "gaps in seq are reported" do
    events = [arrival("T1", 1, "A", t("08:00")), arrival("T1", 4, "B", t("09:00"))]
    assert Clock.anomalies(events) == [{:gap_in_seq, 1, 4}]
  end

  test "known_times lists every event whose true time is known" do
    events = [
      power_on("T1", 1, reset("00:00")),
      arrival("T1", 2, "A", reset("00:30")),
      check("T1", 3, reset("01:00"), t("08:00"))
    ]

    assert Clock.known_times(events) == [{1, t("07:00")}, {2, t("07:30")}, {3, t("08:00")}]
  end

  test "events in a segment without a clock check have no known time" do
    events = [power_on("T1", 1, reset("00:00")), arrival("T1", 2, "A", reset("00:30"))]
    assert Clock.known_times(events) == []
  end

  property "order and duplicates of input events do not change the result" do
    events = [
      arrival("T1", 1, "A", t("06:00")),
      power_on("T1", 2, reset("00:00")),
      arrival("T1", 3, "B", reset("01:00")),
      check("T1", 4, reset("02:00"), t("10:00")),
      power_on("T1", 5, reset("00:00")),
      arrival("T1", 6, "C", reset("00:20"))
    ]

    expected = {Clock.resolve(events), Clock.anomalies(events)}

    check all(seed <- integer(1..1_000_000)) do
      shuffled = shuffle_dup(events, seed)
      assert {Clock.resolve(shuffled), Clock.anomalies(shuffled)} == expected
    end
  end
end
