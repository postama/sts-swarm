defmodule SpireSwarm.Worker do
  @moduledoc false
  use GenServer

  alias SpireSwarm.EngineVersion

  def start_link(_args), do: GenServer.start_link(__MODULE__, nil, name: :spire_swarm_worker)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(["engine_version"], _from, state),
    do: {:reply, EngineVersion.version(), state}
end
