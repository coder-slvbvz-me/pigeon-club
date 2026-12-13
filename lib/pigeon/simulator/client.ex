defmodule Pigeon.Simulator.Client do
  @moduledoc """
  Sends one event to `POST /events` the way a real timer would: retries on
  network errors, timeouts and 5xx with capped backoff until the app takes
  it; a 4xx is a bug in the event and is logged, not retried.
  """
  require Logger

  @max_backoff_ms 30_000

  @spec send_event(String.t(), map()) :: :ok | {:rejected, integer(), term()}
  def send_event(base_url, event, attempt \\ 1) do
    case Req.post(base_url <> "/events", json: event, retry: false, receive_timeout: 10_000) do
      {:ok, %{status: status}} when status in 200..299 ->
        :ok

      {:ok, %{status: status, body: body}} when status in 400..499 ->
        Logger.error("simulator: event rejected (#{status}): #{inspect(body)} #{inspect(event)}")
        {:rejected, status, body}

      other ->
        backoff = min(200 * Integer.pow(2, min(attempt, 8)), @max_backoff_ms)

        Logger.warning(
          "simulator: send failed (#{describe(other)}), retry ##{attempt} in #{backoff} ms"
        )

        Process.sleep(backoff)
        send_event(base_url, event, attempt + 1)
    end
  end

  defp describe({:ok, %{status: status}}), do: "HTTP #{status}"
  defp describe({:error, exception}), do: Exception.message(exception)
end
