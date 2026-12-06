defmodule SpireSwarm.Worker do
  @moduledoc false
  use GenServer

  alias SpireSwarm.{EngineVersion, Rollout, TacticalWorker, Trace}

  @kinds %{"combat" => :combat, "run" => :run}

  def start_link(_args), do: GenServer.start_link(__MODULE__, nil, name: :spire_swarm_worker)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(["engine_version"], _from, state),
    do: {:reply, EngineVersion.version(), state}

  def handle_call(["trace", kind, seed, ascension], _from, state)
      when is_map_key(@kinds, kind) and is_integer(seed),
      do: trace_reply(fn -> Trace.run(Map.fetch!(@kinds, kind), seed, ascension) end, state)

  def handle_call(["trace", kind, seed, start, count, digest, ascension], _from, state)
      when is_map_key(@kinds, kind) and is_integer(seed),
      do:
        trace_reply(
          fn ->
            Trace.verified(Map.fetch!(@kinds, kind), seed, start, count, digest, ascension)
          end,
          state
        )

  def handle_call(
        ["trace", "tactical_self_play", seed, simulations, episode, ascension, evaluation],
        _from,
        state
      )
      when is_map(state) and is_integer(seed) and simulations in 1..64 and is_binary(episode),
      do:
        trace_reply(
          fn ->
            TacticalWorker.trace(
              seed,
              simulations,
              episode,
              settings(ascension, evaluation),
              state
            )
          end,
          state
        )

  def handle_call(["playback", "tactical_self_play", seed, json, ascension], _from, state)
      when is_integer(seed) and is_binary(json),
      do: trace_reply(fn -> playback(:tactical, seed, JSON.decode(json), ascension) end, state)

  def handle_call(
        ["playback", "campaign_self_play", seed, json, ascension, character],
        _from,
        state
      )
      when is_integer(seed) and is_binary(json),
      do:
        trace_reply(
          fn -> playback({:campaign, character}, seed, JSON.decode(json), ascension) end,
          state
        )

  def handle_call(
        [
          "campaign_segment",
          seed,
          simulations,
          checkpoint,
          digest,
          ascension,
          evaluation,
          character
        ],
        _from,
        state
      )
      when is_map(state) and is_integer(seed) and simulations in 1..64,
      do:
        trace_reply(
          fn ->
            TacticalWorker.campaign(
              seed,
              simulations,
              checkpoint,
              digest,
              [character: character] ++ settings(ascension, evaluation),
              state
            )
          end,
          state
        )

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

  def handle_call(["tactical_experience", seed, simulations, ascension, evaluation], _from, state)
      when is_map(state) do
    result =
      Task.await(
        Task.async(fn ->
          TacticalWorker.experience(seed, simulations, settings(ascension, evaluation), state)
        end),
        :infinity
      )

    {:reply, JSON.encode!(result), state}
  end

  def handle_call(["tactical_frames", json], _from, state) when is_map(state) do
    {:reply, JSON.encode!(TacticalWorker.frames(json, state)), state}
  end

  def handle_call(["tensor_bridge_probe", json], _from, state) when is_map(state),
    do: task_reply(fn -> JSON.encode!(TacticalWorker.bridge_probe(json, state)) end, state)

  def handle_call(["rollout_outcomes", kind, start, count, ascension], _from, state)
      when is_map_key(@kinds, kind) and is_integer(start) and is_integer(count) and count > 0 do
    outcomes =
      Task.await(
        Task.async(fn -> Rollout.outcomes(Map.fetch!(@kinds, kind), start, count, ascension) end),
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

  def handle_call([kind, start, count, ascension], _from, state)
      when is_map_key(@kinds, kind) and is_integer(start) and is_integer(count) and count > 0 do
    # Give each chunk a short-lived heap, as in the native task benchmark.
    kind = Map.fetch!(@kinds, kind)

    result =
      Task.await(
        Task.async(fn -> Rollout.run_chunk(kind, start, count, ascension) end),
        :infinity
      )

    {:reply, JSON.encode!(result), state}
  end

  defp playback(:tactical, seed, {:ok, [selected, summary]}, ascension),
    do: Trace.tactical_playback(seed, selected, summary, ascension)

  defp playback({:campaign, character}, seed, {:ok, [strategic, combats, summary]}, ascension),
    do: Trace.campaign_playback(seed, strategic, combats, summary, ascension, character)

  defp playback(_kind, _seed, _payload, _ascension),
    do: %{error: "Invalid recorded playback payload."}

  defp settings(ascension, evaluation), do: [ascension: ascension, evaluation: evaluation]

  defp trace_reply(callback, state), do: task_reply(fn -> JSON.encode!(callback.()) end, state)

  defp task_reply(callback, state),
    do: {:reply, Task.await(Task.async(callback), :infinity), state}
end
