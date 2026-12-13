defmodule Pigeon.Simulator.EndToEndTest do
  @moduledoc """
  The whole chain inside the test suite: the app serves HTTP on a random
  port, the simulator plays a season through `POST /events` with retries,
  and `mix pigeon.verify` compares the API with the simulator's truth.
  """
  use Pigeon.DataCase, async: false

  import ExUnit.CaptureLog

  @moduletag :tmp_dir

  setup do
    {:ok, server} =
      start_supervised(
        {Bandit, plug: PigeonWeb.Endpoint, port: 0, ip: :loopback, startup_log: false}
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(Mix.Shell.IO) end)
    %{url: "http://127.0.0.1:#{port}"}
  end

  defp verify(url, dir) do
    Mix.Tasks.Pigeon.Verify.run(["--url", url, "--dir", dir])
    :ok
  catch
    :exit, {:shutdown, 1} -> :failed
  end

  defp messages do
    receive do
      {:mix_shell, _, [msg]} -> [msg | messages()]
    after
      0 -> []
    end
  end

  test "a simulated season over HTTP matches the truth", %{url: url, tmp_dir: dir} do
    config = %{
      Pigeon.Simulator.config()
      | url: url,
        seed: 11,
        speed: 0,
        max_gap_s: 0,
        seasons: 1,
        expected_dir: dir
    }

    capture_log(fn -> assert Pigeon.Simulator.run(config: config, idle?: false) == :ok end)

    assert verify(url, dir) == :ok
    assert Enum.any?(messages(), &(&1 =~ "6/6 races match."))
  end

  test "verify fails on a difference and when there is nothing to verify",
       %{url: url, tmp_dir: dir} do
    assert verify(url, dir) == :failed
    assert Enum.any?(messages(), &(&1 =~ "No expected results"))

    File.write!(Path.join(dir, "R404.json"), ~s([{"ring":"UA-1","speed_m_per_min":1000.0}]))
    assert verify(url, dir) == :failed
    assert Enum.any?(messages(), &(&1 =~ "FAIL  R404: HTTP 404"))
  end

  test "simulator settings come from the environment" do
    System.put_env("SIM_SEASONS", "2")
    System.put_env("SIM_SPEED", "60")
    on_exit(fn -> Enum.each(~w(SIM_SEASONS SIM_SPEED), &System.delete_env/1) end)

    assert %{seasons: 2, speed: 60, seed: 42} = Pigeon.Simulator.config()
    System.put_env("SIM_SEASONS", "0")
    assert Pigeon.Simulator.config().seasons == :infinity
  end

  defmodule SlowStart do
    @moduledoc false
    # /health answers 503 on the first call, as an app that is still starting.
    def init(agent), do: agent

    def call(conn, agent) do
      status = if Agent.get_and_update(agent, &{&1, &1 + 1}) == 0, do: 503, else: 200
      Plug.Conn.send_resp(conn, status, "")
    end
  end

  test "the simulator waits until the app is healthy" do
    {:ok, agent} = Agent.start_link(fn -> 0 end)

    {:ok, server} =
      start_supervised(
        {Bandit, plug: {SlowStart, agent}, port: 0, ip: :loopback, startup_log: false},
        id: :slow
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    config = %{Pigeon.Simulator.config() | url: "http://127.0.0.1:#{port}", seasons: 0}

    capture_log(fn -> assert Pigeon.Simulator.run(config: config, idle?: false) == :ok end)
    # one 503, then 200
    assert Agent.get(agent, & &1) == 2
  end
end
