defmodule SpireSwarm.EngineVersion do
  @moduledoc false

  @root Path.expand("../../..", __DIR__)
  @inventory_path Path.join(@root, "swarm/web/asset_inventory.json")
  @external_resource @inventory_path
  @inventory @inventory_path |> File.read!() |> JSON.decode!()
  @assets Enum.flat_map(@inventory, fn {_group, assets} -> assets end)
  @version_assets for %{"path" => path, "fingerprints" => tags} <- @assets,
                      "version" in tags,
                      do: path
  @schema_assets for %{"path" => path, "fingerprints" => tags} <- @assets,
                     "schema" in tags,
                     do: path
  @trainer_assets for %{"path" => path, "fingerprints" => tags} <- @assets,
                      "trainer" in tags,
                      do: path
  @sim_patterns [
    "sim/Cargo.toml",
    "sim/Cargo.lock",
    "sim/crates/{spire_core,spire_wasm}/Cargo.toml",
    "sim/crates/{spire_core,spire_wasm}/src/**/*.rs",
    "sim/data/board_game_catalog.json"
  ]
  @otp_exclusions [
    "swarm/lib/spire_swarm/engine_version.ex",
    "swarm/lib/spire_swarm/node_bridge.ex"
  ]
  @otp_paths Path.wildcard(Path.join(@root, "swarm/lib/spire_swarm/**/*.ex"))
             |> Enum.reject(&(Path.relative_to(&1, @root) in @otp_exclusions))
  @sim_paths Enum.flat_map(@sim_patterns, &Path.wildcard(Path.join(@root, &1)))
  @web_path fn path -> Path.join(@root, "swarm/web/" <> path) end
  @generated_wasm_paths for %{"path" => path} <- @assets,
                            String.starts_with?(path, "rust_wasm/"),
                            do: @web_path.(path)
  @paths (@sim_paths ++ @otp_paths ++ Enum.map(@version_assets, @web_path))
         |> Enum.reject(&(&1 in @generated_wasm_paths and not File.exists?(&1)))
         |> Enum.sort()

  for path <- Enum.uniq(@paths ++ @generated_wasm_paths), do: @external_resource(path)

  @wasm_path Enum.find(@generated_wasm_paths, &String.ends_with?(&1, "_bg.wasm"))

  @schema_paths [
    Path.join(@root, "sim/data/board_game_catalog.json") | Enum.map(@schema_assets, @web_path)
  ]
  @trainer_paths Enum.map(@trainer_assets, @web_path)

  # Keep the fingerprint keys stable across the simulator directory rename.
  @fingerprint_entry fn path ->
    key = path |> Path.relative_to(@root) |> String.replace_prefix("sim/", "rust/")
    {key, File.read!(path)}
  end

  @schema_sha256 @schema_paths
                 |> Enum.sort()
                 |> Enum.map(@fingerprint_entry)
                 |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
                 |> then(&:crypto.hash(:sha256, &1))
                 |> Base.encode16(case: :lower)

  @trainer_sha256 @trainer_paths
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
    sim_paths = Enum.flat_map(@sim_patterns, &Path.wildcard(Path.join(@root, &1)))
    otp_paths = Path.wildcard(Path.join(@root, "swarm/lib/spire_swarm/**/*.ex"))
    otp_paths = Enum.reject(otp_paths, &(Path.relative_to(&1, @root) in @otp_exclusions))
    web_paths = Enum.map(@version_assets, &Path.join(@root, "swarm/web/" <> &1))
    web_paths = Enum.reject(web_paths, &(&1 in @generated_wasm_paths and not File.exists?(&1)))
    Enum.sort(sim_paths ++ otp_paths ++ web_paths) != @paths
  end
end
