defmodule PigeonWeb.RaceLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  @race %{
    "type" => "race",
    "race_id" => "R1",
    "release_at" => "2026-06-01T07:00:00Z",
    "entries" => [
      %{"ring" => "UA-1", "loft_id" => "L1"},
      %{"ring" => "UA-2", "loft_id" => "L2"},
      %{"ring" => "UA-3", "loft_id" => "L2"}
    ],
    "distances_m" => %{"L1" => 120_000, "L2" => 100_000}
  }

  defp ingest!(event), do: {:ok, _} = Pigeon.Ingest.ingest(event)

  defp arrival(timer, seq, ring, clock),
    do: %{
      "type" => "arrival",
      "timer_id" => timer,
      "seq" => seq,
      "race_id" => "R1",
      "ring" => ring,
      "clock" => clock
    }

  test "the race list says what to expect when there is no data", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/races")
    assert has_element?(view, "#no-races")
  end

  test "the race list shows races and updates when events arrive", %{conn: conn} do
    ingest!(@race)
    {:ok, view, _} = live(conn, ~p"/ui/races")
    assert has_element?(view, "#race-R1", "R1")
    assert view |> element("#race-R1") |> render() =~ "—"

    ingest!(arrival("T1", 1, "UA-1", "2026-06-01T09:00:00Z"))
    assert_receive_refresh(view)
    assert view |> element("#race-R1") |> render() =~ "UA-1"
  end

  test "results page matches the API and explains statuses", %{conn: conn} do
    ingest!(@race)
    ingest!(arrival("T2", 1, "UA-2", "2026-06-01T08:20:00Z"))

    ingest!(%{
      "type" => "power_on",
      "timer_id" => "T1",
      "seq" => 1,
      "clock" => "2000-01-01T00:00:00Z"
    })

    ingest!(arrival("T1", 2, "UA-901", "2000-01-01T02:00:00Z"))

    ingest!(%{
      "type" => "clock_check",
      "timer_id" => "T1",
      "seq" => 3,
      "clock" => "2000-01-01T03:00:00Z",
      "true_time" => "2026-06-01T10:00:00Z"
    })

    ingest!(%{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-901"})
    ingest!(arrival("T2", 2, "UA-77", "2026-06-01T08:30:00Z"))

    {:ok, view, html} = live(conn, ~p"/ui/races/R1")

    api = conn |> get(~p"/races/R1/results") |> json_response(200)

    assert [
             %{"ring" => "UA-2", "speed_m_per_min" => 1250.0},
             %{"ring" => "UA-1", "speed_m_per_min" => 1000.0}
           ] = api

    assert view |> element("#results #ring-UA-2") |> render() =~ "1 250,00 м/хв"
    ua1 = view |> element("#results #ring-UA-1") |> render()
    assert ua1 =~ "1 000,00 м/хв"
    assert ua1 =~ "→ UA-901 (замінено)"
    assert ua1 =~ "≈ виправлено"

    assert view |> element("#unranked #ring-UA-3") |> render() =~ "немає"
    assert view |> element("#not-entered") |> render() =~ "UA-77"
    assert html =~ "Випуск"
  end

  test "results page updates live", %{conn: conn} do
    ingest!(@race)
    {:ok, view, _} = live(conn, ~p"/ui/races/R1")
    assert has_element?(view, "#nobody-yet")

    ingest!(arrival("T1", 1, "UA-1", "2026-06-01T09:00:00Z"))
    assert_receive_refresh(view)
    assert has_element?(view, "#results #ring-UA-1")
  end

  test "unknown race", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/races/nope")
    assert has_element?(view, "#not-found")
  end

  test "ring and race ids are escaped", %{conn: conn} do
    ingest!(%{
      @race
      | "race_id" => "<b>x</b>",
        "entries" => [%{"ring" => "<i>r</i>", "loft_id" => "L1"}]
    })

    {:ok, _view, html} = live(conn, ~p"/ui/races")
    refute html =~ "<b>x</b>"
    assert html =~ "&lt;b&gt;x&lt;/b&gt;"
  end

  # The first render lets the view handle the PubSub message (which queues
  # :refresh with a 0 ms debounce in tests); the second one sees the refresh.
  defp assert_receive_refresh(view) do
    render(view)
    render(view)
  end
end
