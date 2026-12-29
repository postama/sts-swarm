defmodule SpireSwarm.EngineVersionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.EngineVersion

  @otp_exclusions [
    # The fingerprint module cannot hash itself; node_bridge is the host CLI bridge.
    "swarm/lib/spire_swarm/engine_version.ex",
    "swarm/lib/spire_swarm/node_bridge.ex"
  ]

  test "tracks simulator, OTP, and inventory browser assets with stable fingerprints" do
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

    inventory_path = "swarm/web/asset_inventory.json"
    inventory = root |> Path.join(inventory_path) |> File.read!() |> JSON.decode!()
    assert MapSet.member?(resources, inventory_path)

    assert Enum.all?(inventory, fn {_group, entries} ->
             entries != [] and Enum.all?(entries, &Map.has_key?(&1, "path"))
           end)

    assets = Enum.flat_map(inventory, fn {_group, entries} -> entries end)
    asset_paths = Enum.map(assets, & &1["path"])
    assert length(asset_paths) == MapSet.size(MapSet.new(asset_paths)), "inventory groups overlap"
    refute Enum.any?(asset_paths, &String.starts_with?(&1, ["ui/", "signaling/"]))

    for asset <- assets, "version" in asset["fingerprints"] do
      rel = "swarm/web/" <> asset["path"]
      assert MapSet.member?(resources, rel), "inventory asset missing from EngineVersion: #{rel}"
    end

    refute Enum.any?(resources, &String.starts_with?(&1, ["swarm/ui/", "swarm/signaling/"]))
    vocabulary = "swarm/web/vocabulary.json"
    assert MapSet.member?(resources, vocabulary)
    vocabulary_bytes = File.read!(Path.join(root, vocabulary))
    vocabulary_hash = :crypto.hash(:sha256, vocabulary_bytes) |> Base.encode16(case: :lower)
    assert vocabulary_hash =~ ~r/\A[0-9a-f]{64}\z/

    schema_paths = fingerprint_paths(inventory, "schema") ++ ["sim/data/board_game_catalog.json"]
    trainer_paths = fingerprint_paths(inventory, "trainer")

    version_paths =
      simulator_files ++
        (otp_files -- @otp_exclusions) ++
        (fingerprint_paths(inventory, "version")
         |> Enum.filter(&File.exists?(Path.join(root, &1))))

    assert EngineVersion.schema_sha256() == fingerprint(root, schema_paths, true)
    assert EngineVersion.trainer_sha256() == fingerprint(root, trainer_paths, false)
    assert EngineVersion.version() == fingerprint(root, version_paths, true)

    for asset <- assets, asset["fingerprints"] == [] do
      refute MapSet.member?(resources, "swarm/web/" <> asset["path"])
    end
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

  defp fingerprint_paths(inventory, tag) do
    inventory
    |> Enum.flat_map(fn {_group, entries} -> entries end)
    |> Enum.filter(&(&1["fingerprints"] && tag in &1["fingerprints"]))
    |> Enum.map(&("swarm/web/" <> &1["path"]))
  end

  defp fingerprint(root, paths, remap_rust?) do
    paths
    |> Enum.map(&Path.join(root, &1))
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
