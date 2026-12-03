defmodule SpireML.Benchmark do
  @moduledoc "Measures complete simulator rollouts, public projection, and tensorization independently."
  alias Spire.ModelObservation
  alias SpireML.{Artifact, Encoder, Rollout, Scenario}

  def run(spec, root, provenance) do
    %{
      "recipe" => recipe,
      "seeds" => [first, last],
      "step_limit" => limit,
      "frame_count" => frame_count,
      "repetitions" => repeats,
      "workers" => workers
    } = spec

    example_recipe = recipe |> Map.put("start", "play") |> Scenario.prepare()
    recipe = Scenario.prepare(recipe)
    # Prepare representative, distinct trusted states outside the timed loops.
    frames =
      for seed <- first..(first + frame_count - 1) do
        {game, _rng} = Scenario.build(example_recipe, seed)
        observation = ModelObservation.observe(game)

        action =
          observation.legal_actions.items |> Enum.sort() |> Enum.find(&match?({:play, _}, &1))

        {game, %{observation: observation, action: action}}
      end

    schema = frames |> Enum.map(&elem(&1, 1)) |> Encoder.schema()
    rollouts = fn seed -> Rollout.finish(recipe, seed, limit) end
    observe = fn {game, _} -> ModelObservation.observe(game) end

    encode = fn {_, %{observation: obs, action: action}} ->
      Encoder.batch([Encoder.prepare(obs, action)], schema)
    end

    measurements =
      for count <- Enum.uniq([1, workers]), into: %{} do
        _ = parallel(first..(first + 3), count, rollouts)
        _ = parallel(Enum.take(frames, 4), count, observe)
        _ = parallel(Enum.take(frames, 4), count, encode)

        timings =
          for _ <- 1..repeats do
            {elapsed, outcomes} = :timer.tc(fn -> parallel(first..last, count, rollouts) end)
            {project_time, _} = :timer.tc(fn -> parallel(frames, count, observe) end)
            {encode_time, _} = :timer.tc(fn -> parallel(frames, count, encode) end)
            terminal = Enum.count(outcomes, fn {status, _} -> status in [:won, :lost] end)
            steps = outcomes |> Enum.map(&elem(&1, 1)) |> Enum.sum()

            %{
              completed: terminal,
              outcomes: Enum.frequencies_by(outcomes, &elem(&1, 0)),
              steps: steps,
              simulations_per_second: rate(terminal, elapsed),
              steps_per_second: rate(steps, elapsed),
              observations_per_second: rate(frame_count, project_time),
              encodings_per_second: rate(frame_count, encode_time)
            }
          end

        {count, timings}
      end

    machine = %{
      os: :os.type(),
      architecture: List.to_string(:erlang.system_info(:system_architecture)),
      schedulers: System.schedulers_online(),
      logical_processors: :erlang.system_info(:logical_processors_available)
    }

    result = %{spec: spec, provenance: provenance, machine: machine, measurements: measurements}
    %{id: Artifact.write(root, :benchmark, result), result: result}
  end

  defp parallel(items, 1, fun), do: Enum.map(items, fun)

  defp parallel(items, workers, fun) do
    items
    |> Task.async_stream(fun, max_concurrency: workers, timeout: :infinity)
    |> Enum.map(fn {:ok, value} -> value end)
  end

  defp rate(count, microseconds), do: count * 1_000_000 / max(microseconds, 1)
end
