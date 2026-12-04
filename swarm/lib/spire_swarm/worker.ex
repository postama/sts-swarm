defmodule SpireSwarm.Worker do
  @moduledoc false
  use GenServer

  alias SpireSwarm.{EngineVersion, Rollout}

  @kinds %{"combat" => :combat, "run" => :run}

  def start_link(_args), do: GenServer.start_link(__MODULE__, nil, name: :spire_swarm_worker)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(["engine_version"], _from, nil), do: {:reply, EngineVersion.version(), nil}

  def handle_call([kind, start, count], _from, nil)
      when is_map_key(@kinds, kind) and is_integer(start) and is_integer(count) and count > 0 do
    # Give each chunk a short-lived heap, as in the native task benchmark.
    kind = Map.fetch!(@kinds, kind)
    result = Task.await(Task.async(fn -> Rollout.run_chunk(kind, start, count) end), :infinity)
    {:reply, JSON.encode!(result), nil}
  end
end
