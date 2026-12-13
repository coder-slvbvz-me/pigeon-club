defmodule PigeonWeb.ResultsTest do
  use PigeonWeb.ConnCase, async: false

  import Pigeon.ScoringFixtures, only: [shuffle_dup: 2]

  @events [
    %{
      "type" => "race",
      "race_id" => "R1",
      "release_at" => "2026-06-01T07:00:00Z",
      "entries" => [
        %{"ring" => "UA-1", "loft_id" => "L1"},
        %{"ring" => "UA-2", "loft_id" => "L2"},
        %{"ring" => "UA-3", "loft_id" => "L2"}
      ],
      "distances_m" => %{"L1" => 120_000, "L2" => 100_000}
    },
    %{
      "type" => "arrival",
      "timer_id" => "T1",
      "seq" => 1,
      "race_id" => "R1",
      "ring" => "UA-1",
      "clock" => "2026-06-01T06:50:00Z"
    },
    %{"type" => "power_on", "timer_id" => "T1", "seq" => 2, "clock" => "2000-01-01T00:00:00Z"},
    %{
      "type" => "arrival",
      "timer_id" => "T1",
      "seq" => 3,
      "race_id" => "R1",
      "ring" => "UA-9",
      "clock" => "2000-01-01T01:00:00Z"
    },
    %{
      "type" => "clock_check",
      "timer_id" => "T1",
      "seq" => 4,
      "clock" => "2000-01-01T02:00:00Z",
      "true_time" => "2026-06-01T10:00:00Z"
    },
    %{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-9"},
    %{
      "type" => "arrival",
      "timer_id" => "T2",
      "seq" => 7,
      "race_id" => "R1",
      "ring" => "UA-2",
      "clock" => "2026-06-01T08:20:00Z"
    },
    %{
      "type" => "arrival",
      "timer_id" => "T2",
      "seq" => 8,
      "race_id" => "R1",
      "ring" => "UA-2",
      "clock" => "2026-06-01T08:25:00Z"
    }
  ]

  @expected [
    %{"ring" => "UA-2", "speed_m_per_min" => 1250.0},
    %{"ring" => "UA-1", "speed_m_per_min" => 1000.0}
  ]

  defp send_all(conn, events), do: Enum.each(events, &post(conn, ~p"/events", &1))

  test "results follow the protocol format", %{conn: conn} do
    send_all(conn, @events)
    assert conn |> get(~p"/races/R1/results") |> json_response(200) == @expected
  end

  test "speeds are written with exactly two decimals", %{conn: conn} do
    send_all(conn, @events)

    assert conn |> get(~p"/races/R1/results") |> response(200) ==
             ~s([{"ring":"UA-2","speed_m_per_min":1250.00},{"ring":"UA-1","speed_m_per_min":1000.00}])
  end

  test "any order with duplicates gives the same results", %{conn: conn} do
    send_all(conn, shuffle_dup(@events, 4242))
    assert conn |> get(~p"/races/R1/results") |> json_response(200) == @expected
  end

  test "a race nobody finished yet returns an empty list", %{conn: conn} do
    send_all(conn, [hd(@events)])
    assert conn |> get(~p"/races/R1/results") |> json_response(200) == []
  end

  test "an unknown race is 404", %{conn: conn} do
    assert %{"errors" => [_]} = conn |> get(~p"/races/nope/results") |> json_response(404)
  end
end
