defmodule PigeonWeb.BirdLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import PigeonWeb.GridHelpers

  defp ingest!(event), do: {:ok, _} = Pigeon.Ingest.ingest(event)

  defp race(id, day, rings),
    do: %{
      "type" => "race",
      "race_id" => id,
      "release_at" => "2026-06-#{day}T07:00:00Z",
      "entries" => Enum.map(rings, &%{"ring" => &1, "loft_id" => "L1"}),
      "distances_m" => %{"L1" => 120_000}
    }

  defp arrival(timer, seq, race, ring, clock),
    do: %{
      "type" => "arrival",
      "timer_id" => timer,
      "seq" => seq,
      "race_id" => race,
      "ring" => ring,
      "clock" => clock
    }

  setup do
    # UA-1 loses its ring after R1 and is entered as UA-901 from R2 on.
    for {id, day, rings} <- [
          {"R1", "01", ["UA-1", "UA-2"]},
          {"R2", "08", ["UA-901", "UA-2"]},
          {"R3", "15", ["UA-901", "UA-2"]}
        ],
        do: ingest!(race(id, day, rings))

    ingest!(%{"type" => "ring_replaced", "old_ring" => "UA-1", "new_ring" => "UA-901"})

    ingest!(arrival("T1", 1, "R1", "UA-1", "2026-06-01T09:00:00Z"))
    ingest!(arrival("T1", 2, "R1", "UA-2", "2026-06-01T09:30:00Z"))
    ingest!(arrival("T1", 3, "R2", "UA-901", "2026-06-08T09:00:00Z"))
    ingest!(arrival("T1", 4, "R3", "UA-901", "2026-06-15T09:00:00Z"))
    ingest!(arrival("T1", 5, "R3", "UA-2", "2026-06-15T09:10:00Z"))
    :ok
  end

  test "a bird with a replaced ring has one history", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds/UA-901")

    assert view |> element("#rings") |> render() =~ "UA-1 → UA-901"
    assert grid_ids(view, "starts") == ["R3", "R2", "R1"]
    assert view |> element("#metrics") |> render() =~ "100 %"
    r2 = grid_row(view, "starts", "R2")
    assert cell(r2, "speed") == "1 000,00 м/хв"
    assert r2["href"] == "/ui/races/R2?ring=UA-901"
  end

  test "the old ring opens the same history", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds/UA-1")
    assert "R3" in grid_ids(view, "starts")
  end

  test "reliability ranking and lost birds", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds")

    ua1 = grid_row(view, "reliable-grid", "UA-1")
    assert cell(ua1, "reliability") == "100 %"
    assert ua1["c"]["bird"]["sub"] == "зараз UA-901"
    assert nested_text(ua1) =~ "R2"
    assert cell(grid_row(view, "reliable-grid", "UA-2"), "reliability") == "67 %"
    # what "reliability" means is the column tooltip, not text above the table
    assert view |> element("#reliable-grid") |> render() =~ "Надійність — частка перегонів"
    refute has_element?(view, "#lost-grid")

    # the second list is a tab; the tab is in the URL
    view |> element("#bird-tabs-lost") |> render_click()
    assert_patch(view, ~p"/ui/birds?tab=lost")
    assert has_element?(view, ~s(#bird-tabs-lost[aria-selected="true"]))
    refute has_element?(view, "#reliable-grid")
    assert cell(grid_row(view, "lost-grid", "UA-2"), "lost") == "1 з 3"
    refute grid_row(view, "lost-grid", "UA-1")
  end

  test "unknown bird", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds/nope")
    assert has_element?(view, "#not-found")
  end
end
