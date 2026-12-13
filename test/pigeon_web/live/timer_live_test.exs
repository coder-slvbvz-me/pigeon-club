defmodule PigeonWeb.TimerLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  defp ingest!(event), do: {:ok, _} = Pigeon.Ingest.ingest(event)

  defp ev(type, seq, clock, extra \\ %{}),
    do: Map.merge(%{"type" => type, "timer_id" => "T1", "seq" => seq, "clock" => clock}, extra)

  setup do
    ingest!(%{
      "type" => "race",
      "race_id" => "R1",
      "release_at" => "2026-06-01T07:00:00Z",
      "entries" => [%{"ring" => "UA-1", "loft_id" => "L1"}],
      "distances_m" => %{"L1" => 120_000}
    })

    ingest!(ev("arrival", 1, "2026-06-01T06:00:00Z", %{"race_id" => "R1", "ring" => "UA-1"}))
    ingest!(ev("power_on", 2, "2000-01-01T00:00:00Z"))
    ingest!(ev("arrival", 3, "2000-01-01T01:00:00Z", %{"race_id" => "R1", "ring" => "UA-1"}))

    ingest!(
      ev("clock_check", 4, "2000-01-01T03:00:00Z", %{"true_time" => "2026-06-01T11:00:00Z"})
    )

    ingest!(ev("power_on", 7, "2000-01-01T00:00:00Z"))
    :ok
  end

  test "timer list shows power cuts and anomalies", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/timers")
    row = view |> element("#timer-T1") |> render()
    assert row =~ "T1"
    # 5 events, 2 arrivals, 2 power cuts, 2 anomalies (gap 4→7, unverified segment)
    assert row =~ ~r/>\s*5\s*<.*>\s*2\s*<.*>\s*2\s*<.*>\s*2\s*</s
    refute row =~ "мовчить"
  end

  test "timeline shows segments, offsets, gaps and anomalies", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/timers/T1")

    assert view |> element("#segment-0") |> render() =~ "справжній час"
    seg1 = view |> element("#segment-1") |> render()
    assert seg1 =~ "Звірка seq 4 дає поправку + 9 648 дн 08:00:00"
    assert view |> element("#event-3") |> render() =~ "≈ 01.06.2026 12:00:00"
    assert view |> element("#segment-2") |> render() =~ "звірки ще немає"
    assert view |> element("#gap-after-4") |> render() =~ "Пропущено seq 5–6"

    anomalies = view |> element("#anomalies") |> render()
    assert anomalies =~ "Пропущено події між seq 4 і seq 7"
    assert anomalies =~ "Після вимкнення світла (seq 7) годинник не звіряли"
  end

  test "timer list survives repeated events (BUG-1)", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/timers")
    ref = Process.monitor(view.pid)
    # a timer retry: the same event again is a duplicate, broadcast on "events"
    {:ok, :duplicate} = Pigeon.Ingest.ingest(ev("power_on", 7, "2000-01-01T00:00:00Z"))
    render(view)
    refute_received {:DOWN, ^ref, :process, _, _}
    assert has_element?(view, "#timer-T1")
  end

  test "updates when the timer sends more", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/timers/T1")
    ingest!(ev("arrival", 8, "2000-01-01T00:30:00Z", %{"race_id" => "R1", "ring" => "UA-1"}))
    render(view)
    assert has_element?(view, "#event-8")
  end

  test "silent timer", %{conn: conn} do
    Application.put_env(:pigeon, :timer_silence_s, -1)
    on_exit(fn -> Application.delete_env(:pigeon, :timer_silence_s) end)

    {:ok, view, _} = live(conn, ~p"/ui/timers/T1")
    assert has_element?(view, "#silent")
  end

  test "unknown timer", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/timers/nope")
    assert has_element?(view, "#not-found")
  end

  test "the result breakdown links to the timer", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/races/R1")
    view |> element("#results #ring-UA-1 button") |> render_click()
    assert has_element?(view, ~s|#breakdown-UA-1 a[href="/ui/timers/T1"]|)
  end
end
