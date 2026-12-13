defmodule Pigeon.ScenariosTest do
  @moduledoc """
  Runs every `test/scenarios/*.json` through the HTTP API (spec 009):
  once in file order, and several times shuffled with duplicates.
  """
  use PigeonWeb.ConnCase, async: false

  import Pigeon.ScoringFixtures, only: [shuffle_dup: 2]

  @dir Path.expand("scenarios", __DIR__)

  for path <- Path.wildcard(Path.join(@dir, "*.json")) |> Enum.sort() do
    @external_resource path
    scenario = path |> File.read!() |> Jason.decode!()

    describe "scenario #{scenario["name"]}" do
      @scenario scenario

      test "in file order", %{conn: conn} do
        run(conn, @scenario["events"], @scenario["expected"])
      end

      for seed <- [1, 2, 3] do
        test "shuffled with duplicates (seed #{seed})", %{conn: conn} do
          run(conn, shuffle_dup(@scenario["events"], unquote(seed)), @scenario["expected"])
        end
      end
    end
  end

  defp run(conn, events, expected) do
    for event <- events do
      assert conn |> post(~p"/events", event) |> json_response(202)
    end

    for {race_id, results} <- expected do
      assert conn |> get(~p"/races/#{race_id}/results") |> json_response(200) == results,
             "race #{race_id}"
    end
  end
end
