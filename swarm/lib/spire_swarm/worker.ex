defmodule SpireSwarm.Worker do
  @moduledoc false
  use GenServer

  alias SpireSwarm.{EngineVersion, Rollout, TacticalWorker}

  @kinds %{"combat" => :combat, "run" => :run}

  def start_link(_args), do: GenServer.start_link(__MODULE__, nil, name: :spire_swarm_worker)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(["engine_version"], _from, state),
    do: {:reply, EngineVersion.version(), state}

  def handle_call(["tactical_configure", json], _from, _state),
    do: {:reply, "ok", TacticalWorker.configure(json)}

  def handle_call(["tactical_run", json, simulations, limit], _from, state) when is_map(state) do
    result =
      Task.await(
        Task.async(fn -> TacticalWorker.run(json, simulations, limit, state) end),
        :infinity
      )

    {:reply, JSON.encode!(result), state}
  end

  def handle_call(["tactical_run_batch", json, simulations, limit], _from, state)
      when is_map(state) do
    result =
      Task.await(
        Task.async(fn -> TacticalWorker.run_batch(json, simulations, limit, state) end),
        :infinity
      )

    {:reply, JSON.encode!(result), state}
  end

  def handle_call(["tactical_experience", seed, simulations], _from, state) when is_map(state) do
    result =
      Task.await(
        Task.async(fn -> TacticalWorker.experience(seed, simulations, state) end),
        :infinity
      )

    {:reply, JSON.encode!(result), state}
  end

  def handle_call(["tactical_frames", json], _from, state) when is_map(state) do
    {:reply, JSON.encode!(TacticalWorker.frames(json, state)), state}
  end

  def handle_call(["rollout_outcomes", kind, start, count], _from, state)
      when is_map_key(@kinds, kind) and is_integer(start) and is_integer(count) and count > 0 do
    outcomes =
      Task.await(
        Task.async(fn -> Rollout.outcomes(Map.fetch!(@kinds, kind), start, count) end),
        :infinity
      )

    {:reply, outcomes |> :erlang.term_to_binary() |> Base.encode64(), state}
  end

  def handle_call(["rollout_summary", kind, json], _from, state) when is_map_key(@kinds, kind) do
    outcomes =
      json
      |> JSON.decode!()
      |> Enum.flat_map(fn part -> :erlang.binary_to_term(Base.decode64!(part), [:safe]) end)

    {:reply, JSON.encode!(Rollout.summarize_chunk(Map.fetch!(@kinds, kind), outcomes)), state}
  end

  def handle_call([kind, start, count], _from, state)
      when is_map_key(@kinds, kind) and is_integer(start) and is_integer(count) and count > 0 do
    # Give each chunk a short-lived heap, as in the native task benchmark.
    kind = Map.fetch!(@kinds, kind)
    result = Task.await(Task.async(fn -> Rollout.run_chunk(kind, start, count) end), :infinity)
    {:reply, JSON.encode!(result), state}
  end
end
