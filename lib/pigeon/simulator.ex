defmodule Pigeon.Simulator do
  @moduledoc """
  Timer simulator (spec 008). Runs from the release, outside the web app:

      bin/pigeon eval "Pigeon.Simulator.run()"

  Configuration (environment):

    * `APP_URL` — where to send events (default `http://localhost:4000`)
    * `SIM_SEED` — season seed (default `42`)
    * `SIM_SPEED` — simulated seconds per real second (default `600`)
    * `SIM_MAX_GAP_S` — longest simulated pause that is actually waited (default `120`)
    * `SIM_SEASONS` — number of seasons, `0` for endless (default `0`)
    * `SIM_EXPECTED_DIR` — where to write expected results (default: none)

  Restarting replays the same seasons: every event is then a duplicate and
  the app must store nothing new.
  """
  require Logger

  alias Pigeon.Simulator.{Client, Runner}

  @doc """
  Plays the seasons, then idles so the container keeps running.
  Options (for tests): `:config` overrides `config/0`, `idle?: false`
  returns when the seasons are sent.
  """
  def run(opts \\ []) do
    {:ok, _} = Application.ensure_all_started([:logger, :req])
    config = Keyword.get_lazy(opts, :config, &config/0)

    Logger.info(
      "simulator: sending to #{config.url}, seed #{config.seed}, speed x#{config.speed}"
    )

    wait_for_app(config.url)
    Runner.run(config)
    Logger.info("simulator: all seasons sent, idle")
    if Keyword.get(opts, :idle?, true), do: Process.sleep(:infinity), else: :ok
  end

  def config do
    %{
      url: System.get_env("APP_URL", "http://localhost:4000"),
      seed: env_int("SIM_SEED", 42),
      speed: env_int("SIM_SPEED", 600),
      max_gap_s: env_int("SIM_MAX_GAP_S", 120),
      seasons:
        case env_int("SIM_SEASONS", 0) do
          0 -> :infinity
          n -> n
        end,
      expected_dir: System.get_env("SIM_EXPECTED_DIR"),
      send: &Client.send_event/2
    }
  end

  defp wait_for_app(url, attempt \\ 1) do
    case Req.get(url <> "/health", retry: false, receive_timeout: 2_000) do
      {:ok, %{status: 200}} ->
        :ok

      _ ->
        if rem(attempt, 10) == 1, do: Logger.info("simulator: waiting for #{url}/health")
        Process.sleep(1_000)
        wait_for_app(url, attempt + 1)
    end
  end

  defp env_int(name, default) do
    case System.get_env(name) do
      nil -> default
      value -> String.to_integer(value)
    end
  end
end
