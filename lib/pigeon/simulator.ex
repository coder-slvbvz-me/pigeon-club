defmodule Pigeon.Simulator do
  @moduledoc """
  Timer simulator entry point (spec 008). Runs outside the web application:

      bin/pigeon eval "Pigeon.Simulator.run()"
  """
  require Logger

  def run do
    {:ok, _} = Application.ensure_all_started(:req)
    Logger.info("simulator: placeholder, nothing to send yet")
    Process.sleep(:infinity)
  end
end
