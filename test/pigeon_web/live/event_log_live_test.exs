defmodule PigeonWeb.EventLogLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import PigeonWeb.GridHelpers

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

  defp event_ids(view), do: grid_ids(view, "events")

  test "retries are counted on the stored event" do
    assert {:ok, :accepted} = ingest!(arrival("T1", 1))
    assert {:ok, :duplicate} = ingest!(arrival("T1", 1))
    assert {:ok, :duplicate} = ingest!(arrival("T1", 1))

    {:ok, raw} = Pigeon.Club.get_raw_event(~s(timer:["T1",1]))
    assert raw.duplicate_count == 2
    assert raw.last_duplicate_at
    assert {raw.timer_id, raw.race_id} == {"T1", "R1"}
  end

  test "newest first; each row can be searched by type, timer and race", %{conn: conn} do
    ingest!(arrival("T1", 1, "R1"))
    ingest!(arrival("T2", 1, "R2"))

    ingest!(%{
      "type" => "power_on",
      "timer_id" => "T1",
      "seq" => 2,
      "clock" => "2000-01-01T00:00:00Z"
    })

    {:ok, view, _} = live(conn, ~p"/ui/events")

    assert view |> element("#events") |> render() =~
             ~s(data-sort="[[&quot;activity&quot;,&quot;desc&quot;]]")

    assert [power_on, t2, t1] = grid_rows(view, "events")
    assert {cell(power_on, "type"), cell(power_on, "timer")} == {"power_on", "T1"}
    assert power_on["c"]["timer"]["sub"] == "seq 2"
    assert {cell(t2, "timer"), cell(t2, "race")} == {"T2", "R2"}
    assert t2["c"]["race"]["h"] == "/ui/races/R2"
    assert cell(t1, "timer") == "T1"
    # newer rows sort after older ones by the received key the grid orders on
    assert power_on["c"]["received"]["s"] >= t1["c"]["received"]["s"]
  end

  test "a new event arrives as a pushed row; a retry updates the counter", %{conn: conn} do
    ingest!(arrival("T1", 1))
    {:ok, view, _} = live(conn, ~p"/ui/events")

    ingest!(arrival("T9", 7))
    render(view)
    assert_push_event(view, "grid:events", %{upsert: [new]})
    assert new.c["timer"].v == "T9"

    ingest!(arrival("T1", 1))
    render(view)
    {:ok, raw} = Pigeon.Club.get_raw_event(~s(timer:["T1",1]))
    assert_push_event(view, "grid:events", %{upsert: [retry]})
    assert retry.id == to_string(raw.id)
    assert retry.c["dups"].v == "1"
    # the initial rows are not resent
    assert length(event_ids(view)) == 1
    # a retry is activity: its row moves up by "Активність", the header counts it
    assert retry.c["activity"].s > retry.c["received"].s
    assert view |> element("#journal-live") |> render() =~ ~r/\+.*1.*нова.*1.*повтор/s
  end

  test "a retry of an event beyond the loaded page still reaches the page", %{conn: conn} do
    Application.put_env(:pigeon, :journal_page, 2)
    on_exit(fn -> Application.delete_env(:pigeon, :journal_page) end)
    for seq <- 1..5, do: ingest!(arrival("T1", seq))
    {:ok, view, _} = live(conn, ~p"/ui/events")
    refute "#{elem(Pigeon.Club.get_raw_event(~s(timer:["T1",1])), 1).id}" in event_ids(view)

    ingest!(arrival("T1", 1))
    render(view)
    assert_push_event(view, "grid:events", %{upsert: [row]})
    assert row.c["dups"].v == "1"
  end

  test "older events load lazily as the grid asks for them", %{conn: conn} do
    Application.put_env(:pigeon, :journal_page, 50)
    on_exit(fn -> Application.delete_env(:pigeon, :journal_page) end)
    for seq <- 1..55, do: ingest!(arrival("T1", seq))
    {:ok, view, _} = live(conn, ~p"/ui/events")

    assert length(event_ids(view)) == 50
    assert view |> element("#events") |> render() =~ ~s(data-more="true")
    # the counter shows every event, not only the loaded page
    assert view |> element("#events") |> render() =~ ~s(data-total="55")
    # the grid pushes "more" when the user scrolls near the end
    render_hook(view, "more", %{})
    assert_push_event(view, "grid:events", %{append: older})
    assert length(older) == 5
    assert view |> element("#events") |> render() =~ ~s(data-more="false")
    render_hook(view, "more", %{})
    refute_push_event(view, "grid:events", %{append: _})
  end

  test "payload is escaped and nested in the row", %{conn: conn} do
    ingest!(%{arrival("T1", 1) | "ring" => "<script>x</script>"})
    {:ok, view, html} = live(conn, ~p"/ui/events")
    refute html =~ "<script>x</script>"
    [row] = grid_rows(view, "events")
    assert [%{"kind" => "code", "v" => json}] = row["x"]
    assert json =~ ~s("ring": "<script>x</script>")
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

    assert_push_event(view, "grid:events", %{upsert: [row]})
    assert row.c["conflicts"].v == "⚠ 1 з іншим вмістом"
    assert row.tone == "warn"
    assert [_, %{v: conflict, b: "warn"}] = row.x
    assert conflict =~ "UA-777"
  end
end
