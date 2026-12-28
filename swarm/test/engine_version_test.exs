defmodule SpireSwarm.EngineVersionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.EngineVersion

  @otp_exclusions [
    "swarm/lib/spire_swarm/engine_version.ex",
    "swarm/lib/spire_swarm/node_bridge.ex"
  ]

  test "tracks every simulator, OTP, and tactical browser asset" do
    root = Path.expand("../..", __DIR__)
    resources = resources(root)

    simulator_files =
      ([
         "sim/Cargo.toml",
         "sim/Cargo.lock",
         "sim/data/board_game_catalog.json",
         "sim/crates/spire_core/Cargo.toml",
         "sim/crates/spire_wasm/Cargo.toml"
       ] ++ Path.wildcard(Path.join(root, "sim/crates/{spire_core,spire_wasm}/src/**/*.rs")))
      |> Enum.map(&Path.relative_to(&1, root))

    assert simulator_files != []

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

    assets = Regex.scan(~r/"([^"]+)"/, asset_block, capture: :all_but_first) |> List.flatten()
    assert assets != []

    engine_source = File.read!(Path.join(root, "swarm/lib/spire_swarm/engine_version.ex"))

    [patterns_block] =
      Regex.run(~r/@patterns \[(.*?)\n  \]/s, engine_source, capture: :all_but_first)

    patterns =
      Regex.scan(~r/"([^"]+)"/, patterns_block, capture: :all_but_first) |> List.flatten()

    for asset <- assets do
      rel = "swarm/web/" <> asset

      if File.exists?(Path.join(root, rel)) do
        assert MapSet.member?(resources, rel), "tactical asset missing from EngineVersion: #{rel}"
      else
        assert String.starts_with?(asset, "rust_wasm/"),
               "missing non-generated tactical asset: #{rel}"

        expanded =
          Enum.flat_map(patterns, fn pattern ->
            case Regex.run(~r/\{([^{}]+)\}/, pattern, capture: :all_but_first) do
              [choices] ->
                Enum.map(
                  String.split(choices, ","),
                  &String.replace(pattern, "{" <> choices <> "}", &1)
                )

              nil ->
                [pattern]
            end
          end)

        assert rel in expanded,
               "missing generated tactical asset pattern in EngineVersion: #{rel}"
      end
    end

    refute Enum.any?(resources, &String.starts_with?(&1, ["swarm/ui/", "swarm/signaling/"]))
    assert EngineVersion.version() =~ ~r/\A[0-9a-f]{64}\z/
  end

  test "keeps every spire_wasm export and browser import in sync" do
    root = Path.expand("../..", __DIR__)
    rust = File.read!(Path.join(root, "sim/crates/spire_wasm/src/lib.rs"))

    wasm_exports =
      Regex.scan(
        ~r/#\[wasm_bindgen(?:\([^\]]*\))?\](?:(?!#\[wasm_bindgen).)*?\bpub\s+(?:async\s+)?fn\s+(\w+)/s,
        rust,
        capture: :all_but_first
      )
      |> List.flatten()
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
          Regex.scan(~r/\bimport\b([^;]*?)\bfrom\s*["'][^"']*spire_wasm\.js["']\s*;?/s, source,
            capture: :all_but_first
          )
        end)
        |> Enum.flat_map(fn [clause] ->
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

  defp resources(root) do
    EngineVersion.__info__(:attributes)
    |> Keyword.get_values(:external_resource)
    |> List.flatten()
    |> Enum.map(&Path.relative_to(&1, root))
    |> MapSet.new()
  end
end
