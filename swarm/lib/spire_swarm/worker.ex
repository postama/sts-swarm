defmodule SpireSwarm.Worker do
  @moduledoc false
  use GenServer

  alias SpireSwarm.{EngineVersion, TacticalWorker, Trace}

  def start_link(_args), do: GenServer.start_link(__MODULE__, nil, name: :spire_swarm_worker)

  @impl true
  def init(nil), do: {:ok, nil}

  @impl true
  def handle_call(["engine_version"], _from, state),
    do: {:reply, EngineVersion.version(), state}

  def handle_call(
        ["playback", "campaign_self_play", seed, json, ascension, character],
        _from,
        state
      )
      when is_integer(seed) and is_binary(json),
      do:
        trace_reply(
          fn -> playback(seed, JSON.decode(json), ascension, character) end,
          state
        )

  def handle_call(
        [
          "campaign_segment",
          seed,
          simulations,
          checkpoint,
          audit,
          ascension,
          evaluation,
          character
        ],
        _from,
        state
      )
      when is_map(state) and is_integer(seed) and simulations in 1..64 and is_boolean(audit),
      do:
        trace_reply(
          fn ->
            TacticalWorker.campaign(
              seed,
              simulations,
              checkpoint,
              audit,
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

  def handle_call(["tactical_frames", json], _from, state) when is_map(state) do
    {:reply, JSON.encode!(TacticalWorker.frames(json, state)), state}
  end

  defp playback(seed, {:ok, [strategic, combats, summary]}, ascension, character),
    do: Trace.campaign_playback(seed, strategic, combats, summary, ascension, character)

  defp playback(_seed, _payload, _ascension, _character),
    do: %{error: "Invalid recorded playback payload."}

  defp settings(ascension, evaluation), do: [ascension: ascension, evaluation: evaluation]

  defp trace_reply(callback, state), do: task_reply(fn -> JSON.encode!(callback.()) end, state)

  defp task_reply(callback, state),
    do: {:reply, Task.await(Task.async(callback), :infinity), state}
end
