defmodule SpireSwarm.LaunchTest do
  use ExUnit.Case, async: true

  alias SpireSwarm.Launch

  test "validates and normalizes fresh CLI configuration for manifests" do
    assert {:ok, normalized, manifest} =
             Launch.validate_cli_launch_config(%{
               "launchMode" => "fresh",
               "initSeed" => 17,
               "rounds" => 4,
               "runsPerRound" => 9,
               "label" => "  smoke  "
             })

    assert normalized["label"] == "smoke"
    assert normalized["width"] == 16
    assert manifest["launch_mode"] == "fresh"
    assert manifest["init_seed"] == 17
    assert manifest["chunk_count"] == 9
    refute Map.has_key?(manifest, "parent_model_revision")
  end

  test "validates resumed config and preserves absent architecture keys" do
    digest = String.duplicate("a", 64)

    assert {:ok, normalized, manifest} =
             Launch.validate_cli_launch_config(%{"launchMode" => "resume", "starting" => digest})

    assert normalized["starting"] == digest
    refute Map.has_key?(normalized, "width")
    assert manifest["parent_model_revision"] == digest
    refute Map.has_key?(manifest, "width")
  end

  test "returns ordered validation issues for unknown and incompatible fields" do
    assert {:error, %{"code" => "INVALID_LAUNCH_CONFIG", "details" => %{"issues" => issues}}} =
             Launch.validate_cli_launch_config(%{
               "launchMode" => "fresh",
               "initSeed" => 0,
               "width" => 16,
               "heads" => 3,
               "z" => true,
               "a" => true
             })

    assert Enum.map(issues, & &1["field"]) == ["a", "z", "heads"]
  end
end
