defmodule SpireSwarm.EngineVersionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.EngineVersion

  test "tracks Rust simulator, Popcorn worker shell, and browser learning from the Swarm project" do
    root = Path.expand("../..", __DIR__)

    resources =
      EngineVersion.__info__(:attributes)
      |> Keyword.get_values(:external_resource)
      |> List.flatten()
      |> Enum.map(&Path.relative_to(&1, root))

    for path <- [
          "sim/crates/spire_core/src/resolver.rs",
          "sim/crates/spire_core/src/search.rs",
          "sim/crates/spire_wasm/src/lib.rs",
          "swarm/lib/spire_swarm/control.ex",
          "swarm/lib/spire_swarm/launch.ex",
          "swarm/lib/spire_swarm/launch/final_panel.ex",
          "swarm/lib/spire_swarm/launch/seeds.ex",
          "swarm/lib/spire_swarm/transport.ex",
          "swarm/web/control_vm.mjs",
          "swarm/web/browser_model.mjs",
          "swarm/web/campaign_experience.mjs",
          "swarm/web/strategic_schema.mjs",
          "swarm/web/tactical_gpu.mjs",
          "swarm/web/tactical_gpu_program.mjs",
          "swarm/web/tactical_gpu.wgsl",
          "swarm/web/tactical_trainer.mjs"
        ] do
      assert path in resources
    end

    refute "swarm/lib/spire_swarm/node_bridge.ex" in resources
    refute Enum.any?(resources, &String.starts_with?(&1, ["swarm/ui/", "swarm/signaling/"]))
    assert EngineVersion.version() =~ ~r/\A[0-9a-f]{64}\z/
  end
end
