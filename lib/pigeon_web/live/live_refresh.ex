defmodule PigeonWeb.LiveRefresh do
  @moduledoc """
  Live pages reload their data after `{:event_ingested, _}` from PubSub.
  Events come in bursts, so a page reloads at most once per interval: the
  first event queues `:refresh`, the rest wait for it.
  """

  import Phoenix.Component, only: [assign: 3]

  @doc "Queue a `:refresh` message unless one is already queued."
  def queue(%{assigns: %{refresh_queued: true}} = socket), do: socket

  def queue(socket) do
    case Application.get_env(:pigeon, :ui_refresh_debounce_ms, 500) do
      0 -> send(self(), :refresh)
      ms -> Process.send_after(self(), :refresh, ms)
    end

    assign(socket, :refresh_queued, true)
  end

  @doc "Call when handling `:refresh`."
  def done(socket), do: assign(socket, :refresh_queued, false)
end
