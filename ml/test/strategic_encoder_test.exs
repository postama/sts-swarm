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
    frame = encode(run, actions)
    [first, second] = Enum.map(frame.actions, &joined_entity(frame, &1, 0))
    refute first.tokens == second.tokens

    assert [card] = Enum.filter(frame.entities, &(Enum.at(&1.fields, 3) == 1))
    assert Enum.at(card.fields, -3) == 2 / 8
    assert Enum.any?(card.tokens, &match?({{:field, :upgrade_mechanics}, _, _, _}, &1))

    schema = Encoder.schema_from_prepared([frame])
    inputs = Encoder.batch([frame], schema)
    assert schema.version == 3
    assert Nx.to_list(inputs["legal_mask"]) == [[1.0, 1.0]]
    assert Nx.shape(inputs["actor_deltas"]) == {1, 2, 1, 22}
    assert frame.entities |> hd() |> Map.fetch!(:fields) |> hd() == 1.0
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

    frame = encode(run, actions)
    [first, second] = Enum.map(frame.actions, &joined_entity(frame, &1, 0))
    assert Enum.any?(first.tokens, &match?({{:field, :body}, _, _, _}, &1))
    refute first.tokens == second.tokens
  end

  test "skipping an opening card offer activates the reward scalar" do
    %{actions: [action]} = encode(setup_run(), [{:item, :skip_run_reward}])
    assert Enum.at(action.scalars, 15) == 1.0
  end

  test "travel joins visible rooms and ignores private RNG" do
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
    frame = encode(run, actions)
    [first, second] = frame.actions

    for %{joins: [source, target, route]} <- frame.actions do
      assert source == target
      assert map_size(source) == 1
      assert map_size(route) == 3
      assert Enum.all?(Map.keys(source), &Map.has_key?(route, &1))
      assert Enum.all?(Map.values(route), &(&1 == 1 / 3))
    end

    refute first.joins == second.joins

    assert frame == encode(%{run | rng: RNG.new(999)}, actions)

    rooms = Map.update!(layout.rooms, "right", &%{&1 | kind: :shop})
    changed = %{run | maps: %{run.maps | exordium: %{layout | rooms: rooms}}}
    refute frame == encode(changed, actions)
  end

  test "choose_run_cards accumulates the fraction of selected copies per deck entity" do
    run = setup_run()
    observation = ModelObservation.observe(run)
    [{_, card} | _] = Enum.to_list(observation.items.deck.items)
    copies = Enum.map(observation.items.deck.items, &elem(&1, 0))
    other = "extra"
    different = %{card | upgrade: nil} |> Map.put(:cost, %{op: :literal, value: 2, unit: :energy})
    observation = update_in(observation.items.deck.items, &MapSet.put(&1, {other, different}))
    reference = {:item, {:choose_run_cards, copies ++ [other]}}
    observation = put_in(observation.legal_actions.items, MapSet.new([reference]))

    %{actions: [action]} =
      Encoder.prepare_run_frame(observation, [reference], [%{status: :resolved}])

    [_, target, _] = action.joins
    assert Enum.sort(Map.values(target)) == [1 / 3, 2 / 3]
  end

  defp joined_entity(frame, action, channel) do
    [{slot, 1.0}] = Enum.to_list(Enum.at(action.joins, channel))
    Enum.fetch!(frame.entities, slot)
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

    recipe = Map.put(@starter, "acts", Map.new(@regions, &{&1, act}))

    {run, _} = Scenario.build(recipe, 42)
    room = %{run.maps.exordium.rooms["right"] | token: true, token_back: :light}
    put_in(run.maps.exordium.rooms["right"], room)
  end
end
