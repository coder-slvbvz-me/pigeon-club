defmodule PigeonWeb.EventLogLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  defp ingest!(event), do: Pigeon.Ingest.ingest(event)

  defp arrival(timer, seq, race \\ "R1"),
    do: %{
      "type" => "arrival",
      "timer_id" => timer,
      "seq" => seq,
      "race_id" => race,
      "ring" => "UA-1",
      "clock" => "2026-06-01T09:00:00Z"
    }

  defp rows(view), do: view |> element("#events") |> render()

  # Event rows in display order (without the "no events" placeholder).
  defp event_rows(view),
    do:
      view
      |> rows()
      |> String.split("<tr id=\"events-")
      |> Enum.drop(1)
      |> Enum.reject(&String.starts_with?(&1, "empty"))

  test "retries are counted on the stored event" do
    assert {:ok, :accepted} = ingest!(arrival("T1", 1))
    assert {:ok, :duplicate} = ingest!(arrival("T1", 1))
    assert {:ok, :duplicate} = ingest!(arrival("T1", 1))

    {:ok, raw} = Pigeon.Club.get_raw_event(~s(timer:["T1",1]))
    assert raw.duplicate_count == 2
    assert raw.last_duplicate_at
    assert {raw.timer_id, raw.race_id} == {"T1", "R1"}
  end

  test "newest first, filters in the URL", %{conn: conn} do
    ingest!(arrival("T1", 1, "R1"))
    ingest!(arrival("T2", 1, "R2"))

    ingest!(%{
      "type" => "power_on",
      "timer_id" => "T1",
      "seq" => 2,
      "clock" => "2000-01-01T00:00:00Z"
    })

    {:ok, view, _} = live(conn, ~p"/ui/events")
    assert [power_on, t2, t1] = event_rows(view)
    assert power_on =~ "power_on"
    assert t2 =~ "T2"
    assert t1 =~ "T1"

    view |> form("#filters", %{"timer_id" => "T1"}) |> render_change()
    assert_patch(view, ~p"/ui/events?timer_id=T1")
    refute rows(view) =~ "R2"
    assert rows(view) =~ "power_on"

    {:ok, view, _} = live(conn, ~p"/ui/events?type=arrival&race_id=R2")
    assert rows(view) =~ "T2"
    refute rows(view) =~ "power_on"
    refute rows(view) =~ ">\n                T1"
  end

  test "a new event appears at the top without a reload; a retry updates the counter",
       %{conn: conn} do
    ingest!(arrival("T1", 1))
    {:ok, view, _} = live(conn, ~p"/ui/events")

    ingest!(arrival("T9", 7))
    render(view)
    [first | _] = event_rows(view)
    assert first =~ "T9"

    ingest!(arrival("T1", 1))
    render(view)
    {:ok, raw} = Pigeon.Club.get_raw_event(~s(timer:["T1",1]))
    assert view |> element("#events-#{raw.id}") |> render() =~ ~r/>\s*1\s*</
  end

  test "pagination", %{conn: conn} do
    for seq <- 1..55, do: ingest!(arrival("T1", seq))
    {:ok, view, _} = live(conn, ~p"/ui/events")

    assert length(event_rows(view)) == 50
    view |> element("#more") |> render_click()
    assert length(event_rows(view)) == 55
    refute has_element?(view, "#more")
  end

  test "payload is escaped and collapsed", %{conn: conn} do
    ingest!(%{arrival("T1", 1) | "ring" => "<script>x</script>"})
    {:ok, view, _} = live(conn, ~p"/ui/events")
    html = rows(view)
    assert html =~ "<details>"
    refute html =~ "<script>x</script>"
  end

  test "a retry with different content is counted and shown, the first version wins",
       %{conn: conn} do
    ingest!(arrival("T1", 1))
    {:ok, view, _} = live(conn, ~p"/ui/events")

    assert {:ok, :duplicate} = ingest!(%{arrival("T1", 1) | "ring" => "UA-777"})
    render(view)

    {:ok, raw} = Pigeon.Club.get_raw_event(~s(timer:["T1",1]))
    assert {raw.duplicate_count, raw.conflict_count} == {1, 1}
    assert raw.payload["ring"] == "UA-1"
    assert raw.last_conflict_payload["ring"] == "UA-777"

    row = view |> element("#events-#{raw.id}") |> render()
    assert row =~ "1 з іншим вмістом"
    assert row =~ "UA-777"
  end
end
