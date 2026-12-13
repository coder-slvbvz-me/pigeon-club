defmodule Pigeon.Simulator.ClientTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Pigeon.Simulator.Client

  @event %{
    "type" => "power_on",
    "timer_id" => "T1",
    "seq" => 1,
    "clock" => "2000-01-01T00:00:00Z"
  }

  # A stub server that answers with the given responses in order.
  defp stub(responses) do
    {:ok, agent} = Agent.start_link(fn -> {responses, []} end)

    plug = fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)

      response =
        Agent.get_and_update(agent, fn {[r | rest], seen} ->
          {r, {if(rest == [], do: [r], else: rest), [Jason.decode!(body) | seen]}}
        end)

      case response do
        :transport_error -> Req.Test.transport_error(conn, :econnrefused)
        {status, json} -> conn |> Plug.Conn.put_status(status) |> Req.Test.json(json)
      end
    end

    {[req_options: [plug: plug], base_backoff_ms: 1], agent}
  end

  defp received(agent), do: agent |> Agent.get(&elem(&1, 1)) |> Enum.reverse()

  test "sends the event as JSON and stops on 202" do
    {opts, agent} = stub([{202, %{status: "accepted"}}])
    assert Client.send_event("http://app", @event, opts) == :ok
    assert received(agent) == [@event]
  end

  test "retries 5xx and network errors until the app takes the event" do
    {opts, agent} =
      stub([{503, %{}}, :transport_error, {500, %{}}, {202, %{status: "duplicate"}}])

    log = capture_log(fn -> assert Client.send_event("http://app", @event, opts) == :ok end)

    assert length(received(agent)) == 4
    assert log =~ "HTTP 503"
    assert log =~ "connection refused"
  end

  test "a 4xx is not retried" do
    {opts, agent} = stub([{422, %{status: "rejected", errors: ["seq is required"]}}])

    log =
      capture_log(fn ->
        assert {:rejected, 422, %{"errors" => ["seq is required"]}} =
                 Client.send_event("http://app", @event, opts)
      end)

    assert length(received(agent)) == 1
    assert log =~ "event rejected (422)"
  end

  test "backoff doubles and is capped at 30 s" do
    assert Enum.map(1..4, &Client.backoff_ms/1) == [400, 800, 1600, 3200]
    assert Client.backoff_ms(50) == 30_000
  end
end
