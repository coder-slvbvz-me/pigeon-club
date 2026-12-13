defmodule PigeonWeb.BirdLiveTest do
  use PigeonWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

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
    assert has_element?(view, "#start-R1")
    assert has_element?(view, "#start-R2")
    assert has_element?(view, "#start-R3")
    assert view |> element("#metrics") |> render() =~ "100 %"
    assert view |> element("#start-R2") |> render() =~ "1 000,00 м/хв"
  end

  test "the old ring opens the same history", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds/UA-1")
    assert has_element?(view, "#start-R3")
  end

  test "reliability ranking and lost birds", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds")

    assert view |> element("#reliable-UA-1") |> render() =~ "100 %"
    assert view |> element("#reliable-UA-1") |> render() =~ "зараз UA-901"
    assert view |> element("#reliable-UA-2") |> render() =~ "67 %"
    assert view |> element("#lost-UA-2") |> render() =~ "1 з 3"
    refute has_element?(view, "#lost-UA-1")
    assert has_element?(view, "#definitions")
  end

  test "unknown bird", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/ui/birds/nope")
    assert has_element?(view, "#not-found")
  end
end
