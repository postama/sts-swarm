defmodule SpireSwarm.EngineVersion do
  @moduledoc false

  @root Path.expand("../../..", __DIR__)
  @patterns [
    "elixir/lib/**/*.{ex,exs}",
    "ml/portable/**/*.{ex,exs}",
    "swarm/lib/spire_swarm/{campaign_self_play,rollout,tactical,tactical_worker,tensor,trace}.ex",
    "swarm/portable/**/*.{ex,exs}",
    # Browser compute assets listed in web/hosting.mjs.
    "swarm/web/{blobs,tactical_experience,tactical_experience_worker,tactical_schema,tactical_trainer,browser_model,train_worker}.mjs",
    "swarm/web/{campaign_experience,campaign_model,campaign_rollout,strategic_schema,strategic_trainer,strategic_vocabulary,experience_inputs}.mjs"
  ]
  @paths Enum.flat_map(@patterns, &Path.wildcard(&1, cd: @root)) |> Enum.sort()
  for path <- @paths, do: @external_resource(Path.join(@root, path))

  @version @paths
           |> Enum.map(fn path -> {path, File.read!(Path.join(@root, path))} end)
           |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
           |> then(&:crypto.hash(:sha256, &1))
           |> Base.encode16(case: :lower)

  def version, do: @version

  def __mix_recompile__? do
    Enum.sort(Enum.flat_map(@patterns, &Path.wildcard(&1, cd: @root))) != @paths
  end
end
