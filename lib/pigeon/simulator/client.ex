defmodule Pigeon.Simulator.Client do
  @moduledoc """
  Sends one event to `POST /events` the way a real timer would: retries on
  network errors, timeouts and 5xx with capped backoff until the app takes
  it; a 4xx is a bug in the event and is logged, not retried.
  """
  require Logger

  @max_backoff_ms 30_000

  @doc """
  Options (for tests): `:req_options` merged into the request (e.g. a
  `plug:` stub), `:base_backoff_ms` (200).
  """
  @spec send_event(String.t(), map(), keyword()) :: :ok | {:rejected, integer(), term()}
  def send_event(base_url, event, opts \\ []), do: attempt(base_url, event, opts, 1)

  @doc "Wait before retry `n`: doubles from the base, capped at 30 s."
  def backoff_ms(n, base \\ 200), do: min(base * Integer.pow(2, min(n, 8)), @max_backoff_ms)

  defp attempt(base_url, event, opts, n) do
    request =
      Keyword.merge(
        [json: event, retry: false, receive_timeout: 10_000],
        Keyword.get(opts, :req_options, [])
      )

    case Req.post(base_url <> "/events", request) do
      {:ok, %{status: status}} when status in 200..299 ->
        :ok

      {:ok, %{status: status, body: body}} when status in 400..499 ->
        Logger.error("simulator: event rejected (#{status}): #{inspect(body)} #{inspect(event)}")
        {:rejected, status, body}

      other ->
        backoff = backoff_ms(n, Keyword.get(opts, :base_backoff_ms, 200))

        Logger.warning(
          "simulator: send failed (#{describe(other)}), retry ##{n} in #{backoff} ms"
        )

        Process.sleep(backoff)
        attempt(base_url, event, opts, n + 1)
    end
  end

  defp describe({:ok, %{status: status}}), do: "HTTP #{status}"
  defp describe({:error, exception}), do: Exception.message(exception)
end
