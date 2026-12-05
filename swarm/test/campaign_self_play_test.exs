defmodule SpireSwarm.CampaignSelfPlayTest do
  use ExUnit.Case, async: true

  alias Spire.{Codec, ModelObservation}
  alias SpireML.Strategic.Runner
  alias SpireSwarm.{CampaignSelfPlay, Experience, Tensor, Trace}
  alias SpireTactical.Features

  @fixture Path.join(__DIR__, "fixtures/strategic_exla/parity.json.gz")

  test "packs the exact CPU EXLA inputs for six public decisions spanning the three printed acts" do
    fixture = @fixture |> File.read!() |> :zlib.gunzip() |> JSON.decode!()

    schema =
      Tensor.schema!(%{
        "version" => Features.version(),
        "scales" => Map.new(Features.scales(), fn {key, scale} -> {to_string(key), scale} end),
        "vocabulary" => fixture["vocabulary"]
      })

    for reference <- fixture["frames"] do
      run = Codec.decode_run(reference["run"])
      frame = Runner.frame(run)

      assert to_string(run.region) == reference["act"]

      assert Enum.map(frame.actions, &inspect(ModelObservation.engine_action(run, &1))) ==
               reference["actions"]

      hashes =
        [CampaignSelfPlay.prepare(frame)]
        |> Tensor.pack(schema)
        |> Map.new(fn {name, tensor} ->
          {name, tensor.data |> Base.decode64!() |> Experience.digest()}
        end)

      assert hashes == reference["input_sha256"], reference["kind"]
    end
  end

  test "runs a seeded campaign deterministically and verifies its inspected experience" do
    guide = fn frame ->
      %{
        policy: List.duplicate(1.0 / length(frame.actions), length(frame.actions)),
        value: [0.5, 0.5]
      }
    end

    options = [simulations: 4, exploration: 1.4, prove_lethal: true, root_preview_weight: 0.75]

    {result, [101, summary, strategic, tactical] = episode} =
      CampaignSelfPlay.play(101, guide, guide, options)

    assert Map.keys(result.final_run.maps) |> Enum.sort() == [:beyond, :city, :exordium]
    assert summary.wins + summary.losses + summary.truncated == 1
    assert summary.combats > 0
    assert strategic != []
    assert tactical != []

    assert Enum.map(strategic, &List.last/1) ==
             List.duplicate(false, length(strategic) - 1) ++ [true]

    digest = Experience.digest(JSON.encode!(episode))
    trace = Trace.campaign(101, guide, guide, options, digest)
    assert trace.verification == :experience_record
    assert trace.summary.floors_cleared == summary.total_floors
    assert trace.summary.hp == summary.hp
    assert Enum.any?(trace.floors, & &1.combat)
  end
end
