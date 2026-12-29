defmodule SpireSwarm.EngineVersion do
  @moduledoc false

  @root Path.expand("../../..", __DIR__)
  @tactical_gpu_pattern "swarm/web/tactical_gpu{.mjs,_program.mjs,.wgsl}"
  @patterns [
    "sim/Cargo.toml",
    "sim/Cargo.lock",
    "sim/crates/{spire_core,spire_wasm}/Cargo.toml",
    "sim/crates/{spire_core,spire_wasm}/src/**/*.rs",
    "sim/data/board_game_catalog.json",
    "swarm/lib/spire_swarm/launch/{final_panel,seeds}.ex",
    "swarm/lib/spire_swarm/{application,blob_coordinator,control,launch,mesh,peer,peer_supervisor,protocol,replica,scheduler,session,transport}.ex",
    "swarm/web/{protocol,replay,replay_worker,control_vm,rust_engine}.mjs",
    "swarm/web/rust_wasm/{spire_wasm.js,spire_wasm_bg.wasm}",
    # Browser compute assets listed in web/hosting.mjs.
    @tactical_gpu_pattern,
    "swarm/web/{blobs,tactical_experience,tactical_experience_worker,tactical_schema,tactical_trainer,browser_model,train_worker}.mjs",
    "swarm/web/{campaign_experience,campaign_model,campaign_rollout,strategic_schema,strategic_trainer,vocabulary,experience_inputs}.mjs",
    "swarm/web/vocabulary.json"
  ]
  @globs Enum.map(@patterns, &Path.join(@root, &1))
  @paths Enum.flat_map(@globs, &Path.wildcard/1) |> Enum.sort()
  @generated_wasm_paths [
    Path.join(@root, "swarm/web/rust_wasm/spire_wasm.js"),
    Path.join(@root, "swarm/web/rust_wasm/spire_wasm_bg.wasm")
  ]
  for path <- Enum.uniq(@paths ++ @generated_wasm_paths), do: @external_resource(path)

  @wasm_path Path.join(@root, "swarm/web/rust_wasm/spire_wasm_bg.wasm")

  @schema_patterns [
    "sim/data/board_game_catalog.json",
    "swarm/web/{tactical_schema,strategic_schema,vocabulary}.mjs",
    "swarm/web/vocabulary.json"
  ]
  @trainer_patterns [
    @tactical_gpu_pattern,
    "swarm/web/{blobs,tactical_schema,tactical_trainer,browser_model,train_worker}.mjs",
    "swarm/web/{campaign_experience,campaign_model,strategic_schema,strategic_trainer,vocabulary,experience_inputs}.mjs",
    "swarm/web/vocabulary.json"
  ]

  # Keep the fingerprint keys stable across the simulator directory rename.
  @fingerprint_entry fn path ->
    key = path |> Path.relative_to(@root) |> String.replace_prefix("sim/", "rust/")
    {key, File.read!(path)}
  end

  @schema_sha256 @schema_patterns
                 |> Enum.flat_map(&Path.wildcard(Path.join(@root, &1)))
                 |> Enum.sort()
                 |> Enum.map(@fingerprint_entry)
                 |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
                 |> then(&:crypto.hash(:sha256, &1))
                 |> Base.encode16(case: :lower)

  @trainer_sha256 @trainer_patterns
                  |> Enum.flat_map(&Path.wildcard(Path.join(@root, &1)))
                  |> Enum.sort()
                  |> Enum.map(fn path -> {Path.relative_to(path, @root), File.read!(path)} end)
                  |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
                  |> then(&:crypto.hash(:sha256, &1))
                  |> Base.encode16(case: :lower)

  @version @paths
           |> Enum.map(@fingerprint_entry)
           |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
           |> then(&:crypto.hash(:sha256, &1))
           |> Base.encode16(case: :lower)

  def version, do: @version
  def schema_sha256, do: @schema_sha256
  def trainer_sha256, do: @trainer_sha256

  def rust_wasm_sha256 do
    case File.read(@wasm_path) do
      {:ok, bytes} -> bytes |> then(&:crypto.hash(:sha256, &1)) |> Base.encode16(case: :lower)
      {:error, _} -> nil
    end
  end

  def __mix_recompile__? do
    Enum.sort(Enum.flat_map(@globs, &Path.wildcard/1)) != @paths
  end
end
