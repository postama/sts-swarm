defmodule SpireSwarm.EngineVersionTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.EngineVersion

  test "tracks simulator, portable search, traces, and browser learning from the Swarm project" do
    root = Path.expand("../..", __DIR__)

    resources =
      EngineVersion.__info__(:attributes)
      |> Keyword.get_values(:external_resource)
      |> List.flatten()
      |> Enum.map(&Path.relative_to(&1, root))

    for path <- [
          "elixir/lib/spire/resolver.ex",
          "ml/portable/tactical/search.ex",
          "swarm/lib/spire_swarm/trace.ex",
          "swarm/web/browser_model.mjs",
          "swarm/web/campaign_experience.mjs",
          "swarm/web/strategic_schema.mjs",
          "swarm/web/tactical_trainer.mjs"
        ] do
      assert path in resources
    end

    refute Enum.any?(resources, &String.starts_with?(&1, ["swarm/ui/", "swarm/signaling/"]))
    assert EngineVersion.version() =~ ~r/\A[0-9a-f]{64}\z/
  end
end
