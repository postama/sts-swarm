defmodule SpireML.StrategicEncoderTest do
  use ExUnit.Case, async: true

  alias Spire.{Consequence, ModelObservation, RNG, Run, RunRewards}
  alias SpireML.{Encoder, Scenario}

  @regions ~w(exordium city beyond)
  @starter %{"mode" => "run", "cards" => ["BGStrike_R"], "copies" => 2}

  test "opening cards have distinct source joins and owned copies aggregate" do
    run = setup_run()
    observation = ModelObservation.observe(run)
    assert observation.phase == :opening_start
    assert observation.opening
    assert observation.boss.members.items != []
    actions = [{:item, {:claim_run_reward, 0}}, {:item, {:claim_run_reward, 1}}]
    [first, second] = encode(run, actions)
    assert [first_join] = Enum.filter(first.entities, &(&1.joins == [1.0, 0.0]))
    assert [second_join] = Enum.filter(second.entities, &(&1.joins == [1.0, 0.0]))
    refute first_join.tokens == second_join.tokens

    for candidate <- [first, second] do
      assert [card] =
               Enum.filter(
                 candidate.entities,
                 &(hd(&1.fields) == 0 and Enum.at(&1.fields, 3) == 1)
               )

      assert Enum.at(card.fields, -3) == 2 / 8
      assert Enum.any?(card.tokens, &match?({{:field, :upgrade_mechanics}, _, _, _}, &1))
    end

    schema = Encoder.schema_from_prepared([first, second])
    assert Encoder.batch([first, second], schema)["joins"] |> Nx.axis_size(0) == 2
  end

  test "the selected revealed reward carries its mechanics into the source join" do
    run = setup_run()

    run = %{
      run
      | phase: :travel,
        position: "start",
        opening: nil,
        rewards: RunRewards.new(normal: 1),
        items: %{run.items | pending: nil}
    }

    run = Run.step(run, {:reveal_reward, :normal})

    actions = [
      {:claim_reward, :normal, {:claim_run_reward, 0}},
      {:claim_reward, :normal, {:claim_run_reward, 1}}
    ]

    [first, second] = encode(run, actions)

    assert [first_join] = Enum.filter(first.entities, &(&1.joins == [1.0, 0.0]))
    assert [second_join] = Enum.filter(second.entities, &(&1.joins == [1.0, 0.0]))
    assert Enum.any?(first_join.tokens, &match?({{:field, :body}, _, _, _}, &1))
    refute first_join.tokens == second_join.tokens
  end

  test "travel joins visible topology and ignores concealed room tokens and RNG" do
    run = setup_run()
    observation = ModelObservation.observe(run)
    [left, right] = Enum.sort(for {"start", _} = path <- observation.map.paths.items, do: path)
    layout = run.maps.exordium

    run = %{
      run
      | phase: :travel,
        position: "start",
        opening: nil,
        items: %{run.items | pending: nil}
    }

    actions = Enum.map([left, right], fn {_, room} -> {:enter_room, room} end)
    [first, second] = encode(run, actions)
    assert Enum.count(first.entities, &(&1.joins == [1.0, 1.0])) == 1
    assert Enum.count(second.entities, &(&1.joins == [1.0, 1.0])) == 1
    refute first == second

    rooms = Map.update!(layout.rooms, "right", &%{&1 | kind: :elite, burning: true})
    changed = %{run | maps: %{run.maps | exordium: %{layout | rooms: rooms}}, rng: RNG.new(999)}
    assert [first, second] == encode(changed, actions)
  end

  defp encode(run, actions) do
    previews =
      Enum.map(actions, &Consequence.preview(run, ModelObservation.engine_action(run, &1)))

    Encoder.prepare_run_frame(ModelObservation.observe(run), actions, previews)
  end

  defp setup_run do
    act = %{
      "start" => "start",
      "rooms" => [
        ["start", 0, "combat"],
        ["left", 1, "campfire"],
        ["right", 1, "campfire"],
        ["boss", 2, "boss"]
      ],
      "paths" => [["start", "left"], ["start", "right"], ["left", "boss"], ["right", "boss"]]
    }

    recipe =
      Map.merge(@starter, %{"acts" => Map.new(@regions, &{&1, act}), "uncertain_future" => true})

    {run, _} = Scenario.build(recipe, 42)
    room = %{run.maps.exordium.rooms["right"] | token: true, token_back: :light}
    put_in(run.maps.exordium.rooms["right"], room)
  end
end
