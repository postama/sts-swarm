defmodule SpireSwarm.EngineVersion do
  @moduledoc false

  @root Path.expand("../../..", __DIR__)
  @patterns [
    "rust/Cargo.toml",
    "rust/Cargo.lock",
    "rust/crates/{spire_core,spire_wasm}/Cargo.toml",
    "rust/crates/{spire_core,spire_wasm}/src/**/*.rs",
    "rust/data/board_game_catalog.json",
    "sim/lib/**/*.{ex,exs}",
    "ml/portable/**/*.{ex,exs}",
    "swarm/lib/spire_swarm/{campaign_self_play,rollout,tactical,tactical_worker,tensor,trace,worker}.ex",
    "swarm/portable/**/*.{ex,exs}",
    "swarm/web/{protocol,replay,replay_worker,worker_pool,rust_engine}.mjs",
    "swarm/web/rust_wasm/{spire_wasm.js,spire_wasm_bg.wasm}",
    # Browser compute assets listed in web/hosting.mjs.
    "swarm/web/{blobs,tactical_experience,tactical_experience_worker,tactical_schema,tactical_trainer,browser_model,train_worker}.mjs",
    "swarm/web/{campaign_experience,campaign_model,campaign_rollout,strategic_schema,strategic_trainer,strategic_vocabulary,playable_categories,experience_inputs}.mjs"
  ]
  @globs Enum.map(@patterns, &Path.join(@root, &1))
  @paths Enum.flat_map(@globs, &Path.wildcard/1) |> Enum.sort()
  for path <- @paths, do: @external_resource(path)

  @wasm_path Path.join(@root, "swarm/web/rust_wasm/spire_wasm_bg.wasm")
  @rust_wasm_sha256 @wasm_path
                    |> File.read!()
                    |> then(&:crypto.hash(:sha256, &1))
                    |> Base.encode16(case: :lower)

  @version @paths
           |> Enum.map(fn path -> {Path.relative_to(path, @root), File.read!(path)} end)
           |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
           |> then(&:crypto.hash(:sha256, &1))
           |> Base.encode16(case: :lower)

  def version, do: @version
  def rust_wasm_sha256, do: @rust_wasm_sha256

  def __mix_recompile__? do
    Enum.sort(Enum.flat_map(@globs, &Path.wildcard/1)) != @paths
  end
end
