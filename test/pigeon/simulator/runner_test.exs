defmodule Pigeon.Simulator.RunnerTest do
  use Pigeon.DataCase, async: false

  alias Pigeon.Simulator.Runner

  @tag :tmp_dir
  test "plays a season into the app and writes the expected results", %{tmp_dir: dir} do
    me = self()

    config = %{
      url: "http://unused",
      seed: 5,
      speed: 0,
      max_gap_s: 0,
      seasons: 1,
      expected_dir: dir,
      send: fn _url, event ->
        send(me, :sent)
        {:ok, _} = Pigeon.Ingest.ingest(event)
      end
    }

    :ok = Runner.run(config)

    files = File.ls!(dir) |> Enum.sort()
    assert length(files) == 6
    assert_received :sent

    for file <- files do
      race_id = Path.rootname(file)
      expected = dir |> Path.join(file) |> File.read!() |> Jason.decode!()

      actual =
        race_id
        |> Pigeon.Club.race_results!()
        |> Pigeon.Scoring.to_protocol()
        |> Jason.encode!()
        |> Jason.decode!()

      assert actual == expected
    end
  end

  test "replaying the same season stores nothing new" do
    config = %{
      url: "http://unused",
      seed: 9,
      speed: 0,
      max_gap_s: 0,
      seasons: 1,
      expected_dir: nil,
      send: fn _, event -> Pigeon.Ingest.ingest(event) end
    }

    Runner.run(config)
    count = length(Pigeon.Club.list_raw_events!())
    Runner.run(config)
    assert length(Pigeon.Club.list_raw_events!()) == count
  end
end
