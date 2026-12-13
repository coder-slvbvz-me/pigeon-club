defmodule Pigeon.Simulator.Runner do
  @moduledoc """
  Plays seasons in accelerated time against the app (spec 008).

  Simulated time between two sends is divided by `speed`; quiet periods
  longer than `max_gap_s` simulated seconds are skipped, so a week between
  races takes no real time. After a season every event has been sent and the
  expected results are written to `expected_dir/<race_id>.json`.
  """
  require Logger

  alias Pigeon.Simulator.Season

  @type config :: %{
          url: String.t(),
          seed: integer(),
          speed: number(),
          max_gap_s: non_neg_integer(),
          seasons: non_neg_integer() | :infinity,
          expected_dir: String.t() | nil,
          send: (String.t(), map() -> term())
        }

  @spec run(config()) :: :ok
  def run(config) do
    1
    |> Stream.iterate(&(&1 + 1))
    |> Stream.take_while(&(config.seasons == :infinity or &1 <= config.seasons))
    |> Enum.each(&play_season(config, &1))
  end

  @spec play_season(config(), pos_integer()) :: Season.t()
  def play_season(config, n) do
    season = Season.generate(config.seed + n - 1, season: n)
    Logger.info("simulator: season #{n} (seed #{season.seed}): #{inspect(season.stats)}")

    _last_send_at =
      Enum.reduce(season.sends, nil, fn send, previous ->
        wait(previous, send.send_at, config)
        config.send.(config.url, send.event)
        log_progress(send)
        send.send_at
      end)

    write_expected(season, config.expected_dir)

    Logger.info(
      "simulator: season #{n} finished, expected results written for #{map_size(season.expected)} races"
    )

    season
  end

  defp wait(nil, _at, _config), do: :ok

  defp wait(previous, at, config) do
    gap = min(DateTime.diff(at, previous), config.max_gap_s)
    if gap > 0 and config.speed > 0, do: Process.sleep(round(gap * 1000 / config.speed))
  end

  defp log_progress(%{event: %{"type" => "race"} = e}),
    do: Logger.info("simulator: race #{e["race_id"]} announced, release #{e["release_at"]}")

  defp log_progress(%{duplicate?: true, event: e}),
    do: Logger.debug("simulator: resent duplicate #{e["type"]}")

  defp log_progress(_), do: :ok

  defp write_expected(_season, nil), do: :ok

  # `dir` comes from the operator (SIM_EXPECTED_DIR) and file names are race
  # ids the simulator generated itself, never request data.
  # sobelow_skip ["Traversal.FileModule"]
  defp write_expected(season, dir) do
    File.mkdir_p!(dir)

    for {race_id, results} <- season.expected do
      File.write!(Path.join(dir, race_id <> ".json"), Jason.encode!(results, pretty: true))
    end

    :ok
  end
end
