defmodule Spire.XCostTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardCost,
    CardPlay,
    Catalog,
    Choices,
    ChooseEnemy,
    Codec,
    Combat,
    Effect,
    Poison,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/x_cost.json") |> File.read!() |> :json.decode()
  defp own, do: Target.relative(:self)
  defp x(unit), do: Quantity.as(unit, Quantity.played_card(:x_energy))

  defp initial(energy, hand \\ ["copy"]),
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: energy),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: hand))

  test "16 Python cases compare every legal payment and target across 96 outcomes, retaining X after energy gain" do
    assert length(@fixtures["cases"]) == 16
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["outcomes"]))) == 96

    for example <- @fixtures["cases"] do
      card =
        Card.new(
          "x",
          CardCost.x(example["minimum"]),
          :skill,
          Program.sequence([
            Effect.gain_energy(own(), Quantity.literal(:energy, 1)),
            Effect.apply_weak(Target.relative(:target), x(:weak)),
            Effect.apply_poison(
              Target.relative(:target),
              Quantity.add(Quantity.literal(:poison, 1), x(:poison))
            )
          ]),
          target: :enemy
        )

      catalog = Catalog.new([card], %{"copy" => "x"})
      state = %{initial(example["energy"]) | rng: Spire.RNG.new(example["seed"])}

      actions =
        Enum.map(
          example["outcomes"],
          &Action.play_card("copy", "e#{&1["target"]}", &1["x_energy"])
        )

      assert MapSet.new(CardPlay.legal_actions(state, catalog, "p")) == MapSet.new(actions)

      for {action, expected} <- Enum.zip(actions, example["outcomes"]) do
        assert Codec.decode_action(Codec.encode_action(action)) == action
        {done, trace} = CardPlay.play(state, catalog, "p", action)

        assert CardPlay.preview(state, catalog, "p", action) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        assert State.actor!(done, "p").energy == expected["energy"]

        for {enemy, i} <- Enum.with_index(expected["enemies"]) do
          assert State.actor!(done, "e#{i}").weak == enemy["weak"]
          assert Poison.count(done, "e#{i}") == enemy["poison"]
        end

        assert State.zones!(done, "p").discard == ["copy"]
        assert done.rng.state == expected["rng_state"]
        assert hd(trace).amount == action.x_energy
      end

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "zero is an explicit X choice and fixed costs reject extra X, omitted X and unaffordable values" do
    fixed = Card.new("fixed", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    variable = Card.new("x", CardCost.x(), :skill, Effect.gain_block(own(), x(:block)))
    catalog = Catalog.new([fixed, variable], %{"fixed" => "fixed", "copy" => "x"})
    state = initial(0, ["fixed", "copy"])

    assert CardPlay.legal_actions(state, catalog, "p") == [
             Action.play_card("fixed"),
             Action.play_card("copy", nil, 0)
           ]

    for action <- [
          Action.play_card("copy"),
          Action.play_card("copy", nil, 1),
          Action.play_card("fixed", nil, 0)
        ] do
      assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    end

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", nil, 0))
    assert State.actor!(done, "p").block == 0
    assert TurnStats.get(done, "p").cards_played == 1
    assert TurnStats.get(done, "p").skills_played == 1
  end

  test "chosen X survives payment, a later energy change, pending enemy choice and worker replay" do
    card =
      Card.new(
        "x",
        CardCost.x(),
        :skill,
        Program.sequence([
          Effect.gain_energy(own(), Quantity.literal(:energy, 1)),
          ChooseEnemy.new(
            own(),
            :enemy,
            Effect.apply_poison(Target.relative(:chosen_enemy), x(:poison))
          )
        ])
      )

    catalog = Catalog.new([card], %{"copy" => "x"})
    state = initial(3)
    action = Action.play_card("copy", nil, 2)
    {waiting, trace} = CardPlay.play(state, catalog, "p", action)
    assert CardPlay.preview(state, catalog, "p", action) == Choices.result(waiting, trace)
    assert State.actor!(waiting, "p").energy == 2
    assert TurnStats.get(waiting, "p").cards_played == 0
    changed = State.put_actor(waiting, "p", Actor.new(:player, 10, 10, energy: 6))

    {done, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(changed)), "e1", combat: true)

    assert Choices.preview(changed, "e1", combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert done.poison == %{"e1" => 2}
    assert State.actor!(done, "p").energy == 6
    assert State.zones!(done, "p").discard == ["copy"]
    assert TurnStats.get(done, "p").cards_played == 1
  end

  test "a nested free X play uses zero without inheriting its parent's chosen value or charging energy" do
    child_body = Effect.gain_block(own(), Quantity.add(Quantity.literal(:block, 1), x(:block)))
    child = Card.new("child", CardCost.x(1), :skill, child_body)

    parent =
      Card.new(
        "parent",
        CardCost.x(),
        :skill,
        Program.sequence([
          Autoplay.new(own(), "child", :discard, body: child_body),
          Effect.gain_block(own(), x(:block))
        ])
      )

    catalog = Catalog.new([child, parent], %{"copy" => "parent", "child" => "child"})
    state = initial(4) |> State.put_zones("p", Zones.new(hand: ["copy"], discard: ["child"]))
    action = Action.play_card("copy", nil, 3)
    {done, trace} = CardPlay.play(state, catalog, "p", action)

    assert CardPlay.preview(state, catalog, "p", action) == %{
             observation: State.observe(done),
             trace: trace
           }

    assert State.actor!(done, "p").energy == 1
    assert State.actor!(done, "p").block == 4
    assert State.zones!(done, "p").discard == ["child", "copy"]
    assert TurnStats.get(done, "p").cards_played == 2
  end

  test "X cards sort after fixed-cost copies in reference energy-descending discard order" do
    alias Spire.Content.BoardGame.Cards.Concentrate
    variable = Card.new("x", CardCost.x(), :skill, Program.sequence([]))
    fixed = Card.new("zero", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new([variable, fixed, Concentrate.base()], %{
        "copy" => "BGConcentrate",
        "x" => "x",
        "zero" => "zero"
      })

    {waiting, _} =
      CardPlay.play(initial(0, ["copy", "x", "zero"]), catalog, "p", Action.play_card("copy"))

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["x", "zero"],
        combat: true
      )

    assert State.zones!(done, "p").discard == ["zero", "x"]
    assert State.actor!(done, "p").energy == 2
  end

  test "combat actions include the chosen payment and reject old or incomplete worker payloads" do
    card = Card.new("x", CardCost.x(), :skill, Effect.gain_block(own(), x(:block)))
    catalog = Catalog.new([card], %{"copy" => "x"})

    combat =
      Combat.new(
        initial(0, []) |> State.put_zones("p", Zones.new(draw: ["copy"])),
        catalog,
        "p",
        ["e0", "e1"],
        %{"e0" => Program.sequence([]), "e1" => Program.sequence([])},
        hand_size: 1
      )

    {combat, _} = Combat.start(combat)
    action = {:play, Action.play_card("copy", nil, 2)}
    assert action in Combat.legal_actions(combat)
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(combat)), action)
    assert Combat.preview(combat, action) == %{observation: Combat.observe(done), trace: trace}
    assert State.actor!(done.state, "p").block == 2
    assert State.actor!(done.state, "p").energy == 1
    document = :json.decode(Codec.encode_card(card))

    for bad <- [
          update_in(document, ["payload", "cost"], &Map.delete(&1, "minimum")),
          put_in(document, ["payload", "cost", "free_play_x", "value"], 3),
          put_in(document, ["payload", "cost", "minimum", "unit"], "count")
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_card(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    doc = :json.decode(Codec.encode_action(Action.play_card("copy", nil, 0)))

    for bad <- [
          Map.put(doc, "schema_version", 1),
          update_in(doc, ["payload"], &Map.delete(&1, "x_energy"))
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_action(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end
end
