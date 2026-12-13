defmodule PigeonWeb.ProtocolTest do
  use PigeonWeb.ConnCase, async: false

  alias Pigeon.Club

  @race %{
    "type" => "race",
    "race_id" => "R1",
    "release_at" => "2026-06-01T07:00:00Z",
    "entries" => [%{"ring" => "UA-1", "loft_id" => "L1"}],
    "distances_m" => %{"L1" => 120_000}
  }
  @arrival %{
    "type" => "arrival",
    "timer_id" => "T1",
    "seq" => 3,
    "race_id" => "R1",
    "ring" => "UA-1",
    "clock" => "2026-06-01T08:12:30Z"
  }
  @events [
    @race,
    @arrival,
    %{"type" => "power_on", "timer_id" => "T1", "seq" => 4, "clock" => "2000-01-01T00:00:00Z"},
    %{
      "type" => "clock_check",
      "timer_id" => "T1",
      "seq" => 5,
      "clock" => "2000-01-01T01:00:00Z",
      "true_time" => "2026-06-01T10:00:00Z"
    },
    %{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-9"}
  ]

  defp post_event(conn, event), do: post(conn, ~p"/events", event)

  test "every event type is accepted with 202", %{conn: conn} do
    for event <- @events do
      assert %{"status" => "accepted"} = conn |> post_event(event) |> json_response(202)
    end

    assert length(Club.list_raw_events!()) == 5
    assert length(Club.list_timer_events!()) == 3
    assert length(Club.list_ring_replacements!()) == 1
  end

  test "a repeated event is a 202 duplicate and is stored once", %{conn: conn} do
    for event <- @events, _ <- 1..3, do: post_event(conn, event)

    assert %{"status" => "duplicate"} = conn |> post_event(@arrival) |> json_response(202)
    assert length(Club.list_raw_events!()) == 5
    assert length(Club.list_timer_events!()) == 3
    assert length(Club.list_races!()) == 1
  end

  test "first version wins when a different event reuses timer_id + seq", %{conn: conn} do
    post_event(conn, @arrival)
    other = %{@arrival | "ring" => "UA-2"}

    assert %{"status" => "duplicate"} = conn |> post_event(other) |> json_response(202)
    assert [%{ring: "UA-1"}] = Club.list_timer_events!()
  end

  test "an arrival may come before its race", %{conn: conn} do
    assert conn |> post_event(@arrival) |> json_response(202)
    assert conn |> post_event(@race) |> json_response(202)
  end

  test "invalid events are rejected with 422 and nothing is stored", %{conn: conn} do
    body = conn |> post_event(Map.delete(@arrival, "ring")) |> json_response(422)
    assert body == %{"status" => "rejected", "errors" => ["ring is required"]}

    assert %{"errors" => [_]} = conn |> post_event(%{"type" => "landing"}) |> json_response(422)
    assert Club.list_raw_events!() == []
  end

  test "a JSON body that is not an object is rejected with 422", %{conn: conn} do
    conn =
      conn
      |> put_req_header("content-type", "application/json")
      |> post(~p"/events", "[1, 2]")

    assert %{"errors" => ["event must be a JSON object"]} = json_response(conn, 422)
  end

  test "malformed JSON is rejected with 400", %{conn: conn} do
    assert_error_sent 400, fn ->
      conn
      |> put_req_header("content-type", "application/json")
      |> post(~p"/events", "{not json")
    end
  end

  test "subscribers are notified after an event is stored", %{conn: conn} do
    Pigeon.Ingest.Notify.subscribe("race:R1")
    Pigeon.Ingest.Notify.subscribe("timer:T1")
    post_event(conn, @arrival)

    assert_receive {:event_ingested, %{type: :arrival, race_id: "R1", timer_id: "T1"}}
    assert_receive {:event_ingested, %{type: :arrival}}
  end

  test "duplicates do not notify", %{conn: conn} do
    post_event(conn, @arrival)
    Pigeon.Ingest.Notify.subscribe("events")
    post_event(conn, @arrival)
    refute_receive {:event_ingested, _}, 50
  end

  test "a database failure is a 5xx, so the timer retries, and nothing is stored", %{conn: conn} do
    # The test runs inside a sandbox transaction, so this DDL is rolled back.
    Pigeon.Repo.query!("ALTER TABLE ring_replacements RENAME TO ring_replacements_gone")
    event = %{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-9"}

    assert_error_sent 500, fn -> post_event(conn, event) end
    assert Club.list_raw_events!() == []
  end
end
