defmodule SpireSwarm.Control do
  @moduledoc """
  Root control-plane GenServer reachable from JavaScript via `Popcorn.Proxy`
  as `:spire_swarm_control`.
  """

  use GenServer

  alias SpireSwarm.EngineVersion
  alias SpireSwarm.Transport

  @default_name :spire_swarm_control

  def start_link(opts \\ []) do
    {name, init_opts} = Keyword.pop(opts, :name, @default_name)
    GenServer.start_link(__MODULE__, init_opts, name: name)
  end

  @impl true
  def init(_opts) do
    {:ok, %{started_at: System.monotonic_time(:millisecond)}}
  end

  @impl true
  def handle_call(:engine_version, _from, state) do
    {:reply, EngineVersion.version(), state}
  end

  def handle_call(:ping, _from, state) do
    {:reply, :pong, state}
  end

  @impl true
  def handle_cast({:emit, payload}, state) do
    Transport.send_event(payload)
    {:noreply, state}
  end
end
