defmodule SpireSwarm.ControlTest do
  use ExUnit.Case, async: false

  alias SpireSwarm.Control
  alias SpireSwarm.EngineVersion
  alias SpireSwarm.Transport

  defmodule TestTransport do
    @behaviour SpireSwarm.Transport

    @impl true
    def await_ready(_opts), do: :ok

    @impl true
    def run_js(code, args, _opts), do: {:ok, {:ran, code, args}}

    @impl true
    def send_event(payload) do
      if pid = Application.get_env(:spire_swarm, :test_transport_pid) do
        send(pid, {:transport_event, payload})
      end

      :ok
    end
  end

  setup do
    previous = Application.get_env(:spire_swarm, :transport)
    Application.put_env(:spire_swarm, :transport, TestTransport)
    Application.put_env(:spire_swarm, :test_transport_pid, self())

    on_exit(fn ->
      if previous do
        Application.put_env(:spire_swarm, :transport, previous)
      else
        Application.delete_env(:spire_swarm, :transport)
      end

      Application.delete_env(:spire_swarm, :test_transport_pid)
    end)

    :ok
  end

  test "application starts registered :spire_swarm_control GenServer" do
    assert is_pid(GenServer.whereis(:spire_swarm_control))
    assert GenServer.call(:spire_swarm_control, :ping) == :pong
    assert GenServer.call(:spire_swarm_control, :engine_version) == EngineVersion.version()
  end

  test "control process emits events through configured Transport" do
    {:ok, pid} = Control.start_link(name: nil)
    :ok = GenServer.cast(pid, {:emit, %{type: "ready"}})
    assert_receive {:transport_event, %{type: "ready"}}
    GenServer.stop(pid)
  end

  test "Transport delegates run_js and await_ready to configured implementation" do
    assert :ok = Transport.await_ready()
    assert {:ok, {:ran, "() => 1", %{a: 1}}} = Transport.run_js("() => 1", %{a: 1})
  end
end
