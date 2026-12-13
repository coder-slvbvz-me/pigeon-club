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

  describe "result breakdown (spec 011)" do
    setup do
      ingest!(@race)
      ingest!(arrival("T2", 1, "UA-2", "2026-06-01T08:20:00Z"))
      ingest!(arrival("T2", 2, "UA-2", "2026-06-01T08:40:00Z"))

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

      ingest!(%{
        "type" => "power_on",
        "timer_id" => "T3",
        "seq" => 1,
        "clock" => "2000-01-01T00:00:00Z"
      })

      ingest!(arrival("T3", 2, "UA-3", "2000-01-01T01:00:00Z"))
      :ok
    end

    defp open(view, section, ring) do
      view |> element("##{section} #ring-#{ring} button") |> render_click()
      view |> element("#breakdown-#{ring}") |> render()
    end

    test "is closed until asked for", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/ui/races/R1")
      refute has_element?(view, "[id^=breakdown-]")

      open(view, "results", "UA-2")
      assert has_element?(view, "#breakdown-UA-2")

      view |> element("#results #ring-UA-2 button") |> render_click()
      refute has_element?(view, "#breakdown-UA-2")
    end

    test "exact arrival: counted, repeat explained, speed formula", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/ui/races/R1")
      html = open(view, "results", "UA-2")

      assert view |> element("#arrival-T2-1") |> render() =~ "зараховано"
      assert view |> element("#arrival-T2-2") |> render() =~ "повторний захід"
      assert html =~ "100 000 м ÷ (4 800 с ÷ 60) ="
      assert view |> element("#formula-UA-2") |> render() =~ "1 250,00 м/хв"
    end

    test "corrected clock and replaced ring: power_on, clock_check and offset", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/ui/races/R1")
      open(view, "results", "UA-1")
      row = view |> element("#arrival-T1-2") |> render()

      assert row =~ "UA-901 → UA-1"
      assert row =~ "power_on #1"
      assert row =~ "clock_check #3"
      assert row =~ "поправка + 9 648 дн 07:00:00"
      assert row =~ "≈ 01.06.2026 12:00:00"
      assert view |> element("#formula-UA-1") |> render() =~ "120 000 м ÷ (7 200 с ÷ 60) ="
    end

    test "unverified clock: the reason is visible", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/ui/races/R1")
      html = open(view, "unranked", "UA-3")

      assert view |> element("#arrival-T3-2") |> render() =~ "звірки ще немає"
      assert html =~ "годинник таймера ще не звірили"
      refute html =~ "Швидкість ="
    end
  end

  test "anomalies of the race are listed with reasons", %{conn: conn} do
    ingest!(@race)
    # one new ring reported for two birds: its arrival cannot be attributed
    ingest!(%{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-500"})
    ingest!(%{"type" => "ring_replaced", "old_ring" => "UA-2", "new_ring" => "UA-500"})
    ingest!(arrival("T1", 1, "UA-500", "2026-06-01T09:00:00Z"))

    ingest!(%{
      "type" => "power_on",
      "timer_id" => "T1",
      "seq" => 2,
      "clock" => "2000-01-01T00:00:00Z"
    })

    {:ok, view, _} = live(conn, ~p"/ui/races/R1")

    anomalies = view |> element("#anomalies") |> render()
    assert anomalies =~ "нове кільце UA-500 указане для кількох птахів (UA-1, UA-2)"
    assert anomalies =~ ~s(href="/ui/timers/T1")
    assert anomalies =~ "годинник не звіряли"

    assert view |> element("#not-entered") |> render() =~
             "кільце вказане як заміна для кількох птахів"
  end
end
