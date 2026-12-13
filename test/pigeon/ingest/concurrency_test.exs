defmodule Pigeon.Ingest.ConcurrencyTest do
  # Shared sandbox: tasks use the test's connection.
  use Pigeon.DataCase, async: false

  test "the same event sent concurrently is stored once and every sender gets 2xx" do
    event = %{
      "type" => "arrival",
      "timer_id" => "T1",
      "seq" => 1,
      "race_id" => "R1",
      "ring" => "UA-1",
      "clock" => "2026-06-01T08:12:30Z"
    }

    results =
      1..20
      |> Task.async_stream(fn _ -> Pigeon.Ingest.ingest(event) end, max_concurrency: 20)
      |> Enum.map(fn {:ok, r} -> r end)

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert Enum.count(results, &(&1 == {:ok, :accepted})) == 1
    assert length(Pigeon.Club.list_timer_events!()) == 1
  end
end
