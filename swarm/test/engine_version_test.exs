defmodule SpireSwarm.EngineVersionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.EngineVersion

  @otp_exclusions [
    # The fingerprint module cannot hash itself; node_bridge is the host CLI bridge.
    "swarm/lib/spire_swarm/engine_version.ex",
    "swarm/lib/spire_swarm/node_bridge.ex"
  ]

  test "tracks every simulator, OTP, and tactical browser asset" do
    root = Path.expand("../..", __DIR__)
    resources = resources(root)

    rust_sources =
      Path.wildcard(Path.join(root, "sim/crates/{spire_core,spire_wasm}/src/**/*.rs"))

    assert rust_sources != []

    simulator_files =
      ([
         "sim/Cargo.toml",
         "sim/Cargo.lock",
         "sim/data/board_game_catalog.json",
         "sim/crates/spire_core/Cargo.toml",
         "sim/crates/spire_wasm/Cargo.toml"
       ] ++ rust_sources)
      |> Enum.map(&Path.relative_to(&1, root))

    assert Enum.all?(simulator_files, &MapSet.member?(resources, &1)),
           "simulator files missing from EngineVersion: #{inspect(Enum.reject(simulator_files, &MapSet.member?(resources, &1)))}"

    otp_files =
      Path.wildcard(Path.join(root, "swarm/lib/spire_swarm/**/*.ex"))
      |> Enum.map(&Path.relative_to(&1, root))

    assert otp_files != []

    assert Enum.all?(otp_files -- @otp_exclusions, &MapSet.member?(resources, &1)),
           "OTP modules missing from EngineVersion: #{inspect(Enum.reject(otp_files -- @otp_exclusions, &MapSet.member?(resources, &1)))}"

    for path <- @otp_exclusions, do: refute(MapSet.member?(resources, path))

    hosting = File.read!(Path.join(root, "swarm/web/hosting.mjs"))

    [asset_block] =
      Regex.run(~r/export const tacticalAssets = \[(.*?)\];/s, hosting, capture: :all_but_first)

    asset_items =
      asset_block
      |> String.replace(~r/\/\*.*?\*\//s, "")
      |> String.replace(~r/\/\/[^\n]*/, "")
      |> String.split(",")
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    assets =
      Enum.map(asset_items, fn item ->
        assert [_, _, asset] = Regex.run(~r/\A(["'])([^"']+)\1\z/, item)
        asset
      end)

    assert assets != []

    for asset <- assets do
      rel = "swarm/web/" <> asset
      assert MapSet.member?(resources, rel), "tactical asset missing from EngineVersion: #{rel}"
    end

    for rel <- ~w(swarm/web/control_vm.mjs swarm/web/protocol.mjs swarm/web/replay.mjs),
        do:
          assert(
            MapSet.member?(resources, rel),
            "runtime browser module missing from EngineVersion: #{rel}"
          )

    refute Enum.any?(resources, &String.starts_with?(&1, ["swarm/ui/", "swarm/signaling/"]))
    vocabulary = "swarm/web/vocabulary.json"
    assert MapSet.member?(resources, vocabulary)
    vocabulary_bytes = File.read!(Path.join(root, vocabulary))
    vocabulary_hash = :crypto.hash(:sha256, vocabulary_bytes) |> Base.encode16(case: :lower)
    assert vocabulary_hash =~ ~r/\A[0-9a-f]{64}\z/

    schema_patterns = [
      "sim/data/board_game_catalog.json",
      "swarm/web/{tactical_schema,strategic_schema,vocabulary}.mjs",
      vocabulary
    ]

    trainer_patterns = [
      "swarm/web/{tactical_gpu.mjs,tactical_gpu_program.mjs,tactical_gpu.wgsl}",
      "swarm/web/{blobs,tactical_schema,tactical_trainer,browser_model,train_worker}.mjs",
      "swarm/web/{campaign_experience,campaign_model,strategic_schema,strategic_trainer,vocabulary,experience_inputs}.mjs",
      vocabulary
    ]

    assert EngineVersion.schema_sha256() == fingerprint(root, schema_patterns, true)
    assert EngineVersion.trainer_sha256() == fingerprint(root, trainer_patterns, false)

    assert EngineVersion.version() =~ ~r/\A[0-9a-f]{64}\z/
  end

  test "keeps every spire_wasm export and browser import in sync" do
    root = Path.expand("../..", __DIR__)
    rust = File.read!(Path.join(root, "sim/crates/spire_wasm/src/lib.rs"))

    wasm_exports =
      Regex.scan(
        ~r/#\[wasm_bindgen(?:\(([^\]]*)\))?\](?:(?!#\[wasm_bindgen).)*?\bpub\s+(?:async\s+)?fn\s+(\w+)/s,
        rust,
        capture: :all_but_first
      )
      |> Enum.map(fn [attrs, rust_name] ->
        case Regex.run(~r/\bjs_name\s*=\s*["']?(\w+)["']?/, attrs, capture: :all_but_first) do
          [name] -> name
          nil -> rust_name
        end
      end)
      |> MapSet.new()

    assert MapSet.size(wasm_exports) > 0, "no #[wasm_bindgen] function exports found"

    web_imports =
      Path.wildcard(Path.join(root, "swarm/web/**/*.{mjs,js}"))
      |> Enum.reject(fn path ->
        relative = Path.relative_to(path, root)
        String.starts_with?(relative, ["swarm/web/rust_wasm/", "swarm/web/out/"])
      end)
      |> Enum.flat_map(fn path ->
        path
        |> File.read!()
        |> then(fn source ->
          Regex.scan(
            ~r/\bimport\b((?:(?!\bfrom\b)[^;])*?)\bfrom\s*["'][^"']*spire_wasm\.js["']\s*;?/s,
            source,
            capture: :all_but_first
          )
        end)
        |> Enum.flat_map(fn [clause] ->
          assert not Regex.match?(~r/\*\s+as\s+\w+/, clause),
                 "unsupported namespace import: #{clause}"

          assert Regex.match?(~r/\{[^{}]*\}/s, clause),
                 "unsupported spire_wasm.js import syntax: #{clause}"

          Regex.scan(~r/\{([^{}]*)\}/s, clause, capture: :all_but_first)
          |> Enum.flat_map(fn [names] ->
            names
            |> String.split(",")
            |> Enum.map(&(String.split(&1, ~r/\s+as\s+/) |> hd() |> String.trim()))
            |> Enum.reject(&(&1 == ""))
          end)
        end)
      end)
      |> MapSet.new()

    assert MapSet.size(web_imports) > 0, "no named imports from spire_wasm.js found"

    assert wasm_exports == web_imports,
           "spire_wasm export/import mismatch; unreferenced exports: #{inspect(MapSet.difference(wasm_exports, web_imports) |> MapSet.to_list() |> Enum.sort())}; unknown imports: #{inspect(MapSet.difference(web_imports, wasm_exports) |> MapSet.to_list() |> Enum.sort())}"
  end

  defp fingerprint(root, patterns, remap_rust?) do
    patterns
    |> Enum.flat_map(&Path.wildcard(Path.join(root, &1)))
    |> Enum.sort()
    |> Enum.map(fn path ->
      key = Path.relative_to(path, root)
      key = if remap_rust?, do: String.replace_prefix(key, "sim/", "rust/"), else: key
      {key, File.read!(path)}
    end)
    |> :erlang.term_to_binary([:deterministic, {:minor_version, 2}])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp resources(root) do
    EngineVersion.__info__(:attributes)
    |> Keyword.get_values(:external_resource)
    |> List.flatten()
    |> Enum.map(&Path.relative_to(&1, root))
    |> MapSet.new()
  end
end
