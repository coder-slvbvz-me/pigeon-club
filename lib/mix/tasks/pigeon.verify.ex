defmodule Mix.Tasks.Pigeon.Verify do
  @shortdoc "Compares the simulator's expected results with the running app"
  @moduledoc """
  Reads `<dir>/<race_id>.json` written by the simulator at the end of each
  season and compares each with `GET <url>/races/<race_id>/results`.

      mix pigeon.verify [--url http://app:4000] [--dir /expected]

  Defaults come from `APP_URL` and `SIM_EXPECTED_DIR`. Exits with status 1
  on any difference or if there is nothing to verify yet.

  In docker compose: `docker compose run --rm test mix pigeon.verify`
  """
  use Mix.Task

  @impl true
  def run(args) do
    {opts, _} = OptionParser.parse!(args, strict: [url: :string, dir: :string])
    url = opts[:url] || System.get_env("APP_URL", "http://localhost:4000")
    dir = opts[:dir] || System.get_env("SIM_EXPECTED_DIR", "tmp/expected")
    {:ok, _} = Application.ensure_all_started(:req)

    files = dir |> Path.join("*.json") |> Path.wildcard() |> Enum.sort()

    if files == [] do
      Mix.shell().error(
        "No expected results in #{dir} yet: wait for the simulator to finish a season."
      )

      exit({:shutdown, 1})
    end

    failures =
      Enum.reject(files, fn file ->
        race_id = Path.basename(file, ".json")
        expected = file |> File.read!() |> Jason.decode!()

        case Req.get(url <> "/races/" <> URI.encode(race_id) <> "/results", retry: false) do
          {:ok, %{status: 200, body: ^expected}} ->
            Mix.shell().info("ok    #{race_id} (#{length(expected)} birds)")
            true

          {:ok, %{status: status, body: body}} ->
            Mix.shell().error(
              "FAIL  #{race_id}: HTTP #{status}\n  expected #{inspect(expected)}\n  actual   #{inspect(body)}"
            )

            false

          {:error, e} ->
            Mix.shell().error("FAIL  #{race_id}: #{Exception.message(e)}")
            false
        end
      end)

    Mix.shell().info("\n#{length(files) - length(failures)}/#{length(files)} races match.")
    if failures != [], do: exit({:shutdown, 1})
  end
end
