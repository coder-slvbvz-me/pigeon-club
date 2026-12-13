defmodule Pigeon.ScoringTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Pigeon.ScoringFixtures
  alias Pigeon.Scoring

  defp protocol(bundle), do: bundle |> Scoring.results() |> Scoring.to_protocol()

  defp unranked(bundle),
    do: bundle |> Scoring.results() |> Map.get(:unranked) |> Map.new(&{&1.ring, &1.reason})

  test "speed is distance over flight minutes; ties are ordered by ring" do
    # 120 km in 120 min and 100 km in 100 min: both 1000 m/min
    b =
      bundle(events: [arrival("T2", 1, "UA-2", t("08:40")), arrival("T1", 1, "UA-1", t("09:00"))])

    assert protocol(b) == [
             %{ring: "UA-1", speed_m_per_min: 1000.0},
             %{ring: "UA-2", speed_m_per_min: 1000.0}
           ]
  end

  test "fastest first" do
    b =
      bundle(events: [arrival("T1", 1, "UA-1", t("09:00")), arrival("T2", 1, "UA-2", t("08:20"))])

    assert [%{ring: "UA-2", speed_m_per_min: 1250.0}, %{ring: "UA-1"}] = protocol(b)
  end

  test "rounding is half-up to 2 places, computed exactly" do
    # 100_001 m / 40 min = 2500.025
    b =
      bundle(
        distances_m: %{"L1" => 100_001, "L2" => 1},
        events: [arrival("T1", 1, "UA-1", t("07:40"))]
      )

    assert [%{ring: "UA-1", speed_m_per_min: 2500.03}] = protocol(b)
  end

  test "sub-second arrival times and float distances are supported" do
    b =
      bundle(
        distances_m: %{"L1" => 1000.5, "L2" => 1},
        events: [arrival("T1", 1, "UA-1", t("07:01:00.5"))]
      )

    # 1000.5 m / (60.5 s / 60) = 992.231...
    assert [%{ring: "UA-1", speed_m_per_min: 992.23}] = protocol(b)
  end

  test "arrivals before the release and repeated arrivals are ignored" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-1", t("06:30")),
          arrival("T1", 2, "UA-1", t("07:00")),
          arrival("T1", 3, "UA-1", t("09:00")),
          arrival("T1", 4, "UA-1", t("09:05"))
        ]
      )

    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "birds that did not arrive and birds not entered are not ranked" do
    b =
      bundle(
        events: [arrival("T1", 1, "UA-1", t("09:00")), arrival("T1", 2, "UA-77", t("08:00"))]
      )

    result = Scoring.results(b)

    assert [%{ring: "UA-1"}] = Scoring.to_protocol(result)
    assert unranked(b) == %{"UA-2" => :no_arrival}
    assert [%{ring: "UA-77", timer_id: "T1", reason: :not_entered}] = result.not_entered
  end

  test "arrivals for another race do not count" do
    b = bundle(events: [arrival("T1", 1, "UA-1", t("09:00"), "R2")])
    assert protocol(b) == []
  end

  test "a power cut with a clock check: the corrected time is used" do
    b =
      bundle(
        events: [
          power_on("T1", 1, reset("00:00")),
          arrival("T1", 2, "UA-1", reset("01:00")),
          check("T1", 3, reset("03:00"), t("11:00"))
        ]
      )

    # true arrival 09:00
    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "a power cut without a clock check leaves the bird unranked" do
    b =
      bundle(
        events: [power_on("T1", 1, reset("00:00")), arrival("T1", 2, "UA-1", reset("02:00"))]
      )

    assert protocol(b) == []
    assert unranked(b)["UA-1"] == :unverified_clock
  end

  test "the counted arrival is before a power cut: later unverified arrivals don't matter" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-1", t("09:00")),
          power_on("T1", 2, reset("00:00")),
          arrival("T1", 3, "UA-1", reset("01:00"))
        ]
      )

    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "an unverified arrival known to be before the release (by seq order) is skipped" do
    b =
      bundle(
        events: [
          power_on("T1", 1, reset("00:00")),
          # time unknown, but seq 4 below is known to be before the release
          arrival("T1", 2, "UA-1", reset("00:10")),
          power_on("T1", 3, reset("00:00")),
          check("T1", 4, reset("00:00"), t("06:30")),
          arrival("T1", 5, "UA-1", reset("02:30"))
        ]
      )

    # seq 5: 06:30 + 2:30 = 09:00
    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "an unverified arrival that might be the first after the release makes the bird unranked" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-2", t("08:00")),
          power_on("T1", 2, reset("00:00")),
          arrival("T1", 3, "UA-1", reset("00:10")),
          power_on("T1", 4, reset("00:00")),
          check("T1", 5, reset("00:00"), t("09:30")),
          arrival("T1", 6, "UA-1", reset("00:30"))
        ]
      )

    # seq 3 is after 08:00 (known, after release) so it is the first arrival,
    # but its time is unknown.
    assert unranked(b)["UA-1"] == :unverified_clock
  end

  test "ring replacements map arrivals to the entered ring" do
    b =
      bundle(
        replacements: [{"UA-1", "UA-901"}],
        events: [arrival("T1", 1, "UA-901", t("09:00"))]
      )

    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "a forgotten ring replacement: arrival is not attributed" do
    b = bundle(events: [arrival("T1", 1, "UA-901", t("09:00"))])
    assert protocol(b) == []
    assert unranked(b)["UA-1"] == :no_arrival
  end

  test "arrivals of one bird on several timers: the earliest known one counts" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-1", t("09:30")),
          arrival("T2", 1, "UA-1", t("09:00"))
        ]
      )

    assert [%{ring: "UA-1", speed_m_per_min: 1000.0}] = protocol(b)
  end

  test "arrivals of one bird on several timers: an unknown time on any of them makes it unranked" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-1", t("09:30")),
          power_on("T2", 1, reset("00:00")),
          arrival("T2", 2, "UA-1", reset("01:00"))
        ]
      )

    assert unranked(b)["UA-1"] == :unverified_clock
  end

  test "an entry without a distance for its loft is unranked" do
    b = bundle(distances_m: %{"L1" => 120_000}, events: [arrival("T2", 1, "UA-2", t("09:00"))])
    assert unranked(b)["UA-2"] == :no_distance
  end

  test "the full result explains the counted arrival" do
    b =
      bundle(events: [arrival("T1", 1, "UA-1", t("06:00")), arrival("T1", 2, "UA-1", t("09:00"))])

    [ranked] = Scoring.results(b).ranked

    assert ranked.place == 1
    assert ranked.flight_us == 2 * 3600 * 1_000_000
    assert ranked.arrival.seq == 2

    assert Enum.map(ranked.arrivals, &{&1.seq, &1.counted?, &1.position, &1.note}) == [
             {1, false, :before, :before_release},
             {2, true, :after, :counted}
           ]
  end

  test "every arrival of a ranked bird is explained, with the clock correction" do
    b =
      bundle(
        events: [
          arrival("T1", 1, "UA-1", t("06:00")),
          arrival("T1", 2, "UA-1", t("09:00")),
          arrival("T1", 3, "UA-1", t("09:10")),
          power_on("T2", 1, reset("00:00")),
          arrival("T2", 2, "UA-2", reset("01:00")),
          check("T2", 3, reset("02:00"), t("09:00")),
          power_on("T2", 4, reset("00:00")),
          arrival("T2", 5, "UA-2", reset("00:10"))
        ]
      )

    by_ring = Map.new(Scoring.results(b).ranked, &{&1.ring, &1})

    assert Enum.map(by_ring["UA-1"].arrivals, & &1.note) == [:before_release, :counted, :repeat]

    assert [
             %{note: :counted, clock_status: :corrected, power_on_seq: 1, check_seq: 3},
             %{note: :repeat, clock_status: :unverified, power_on_seq: 4, check_seq: nil}
           ] = by_ring["UA-2"].arrivals

    assert by_ring["UA-2"].arrival.true_time == t("08:00")
  end

  test "an unranked bird's arrivals say why it is unranked" do
    b =
      bundle(
        events: [
          power_on("T1", 1, reset("00:00")),
          arrival("T1", 2, "UA-1", reset("00:10")),
          power_on("T1", 3, reset("00:00")),
          check("T1", 4, reset("00:00"), t("09:00")),
          arrival("T1", 5, "UA-1", reset("00:30"))
        ]
      )

    [ua1] = Enum.filter(Scoring.results(b).unranked, &(&1.ring == "UA-1"))
    assert ua1.reason == :unverified_clock
    assert Enum.map(ua1.arrivals, &{&1.seq, &1.note}) == [{2, :unknown_time}, {5, :not_first}]
  end

  property "order and duplicates of events and replacements do not change results" do
    events = [
      arrival("T1", 1, "UA-1", t("06:00")),
      power_on("T1", 2, reset("00:00")),
      arrival("T1", 3, "UA-901", reset("01:00")),
      check("T1", 4, reset("03:00"), t("11:00")),
      arrival("T2", 1, "UA-2", t("08:20")),
      arrival("T2", 2, "UA-2", t("08:30")),
      arrival("T2", 3, "UA-55", t("08:00"))
    ]

    replacements = [{"UA-1", "UA-900"}, {"UA-900", "UA-901"}]
    expected = Scoring.results(bundle(events: events, replacements: replacements))
    assert length(expected.ranked) == 2

    check all(seed <- integer(1..1_000_000)) do
      b = bundle(events: shuffle_dup(events, seed), replacements: shuffle_dup(replacements, seed))
      result = Scoring.results(b)
      assert Scoring.to_protocol(result) == Scoring.to_protocol(expected)
      assert result.unranked == expected.unranked
    end
  end
end
