defmodule Spire.HPCostFixture do
  @moduledoc false
  import ExUnit.Assertions

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    CombatStats,
    Effect,
    Program,
    Quantity,
    State,
    Zones
  }

  def verify(module, name) do
    fixture =
      __DIR__ |> Path.join("../fixtures/" <> name <> ".json") |> File.read!() |> :json.decode()

    for example <- fixture["cases"] do
      key = example["key"]
      c = Enum.find(module.definitions(), &(&1.key == key))
      catalog = Catalog.new(module.definitions(), %{key => key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: 5),
          "e" => Actor.new(:enemy, 40, 40, block: 1, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: [key]))

      initial =
        Enum.reduce(example["history"], initial, fn [op, amount], s ->
          effect =
            case op do
              "damage" -> Effect.damage("p", Quantity.literal(:damage, amount))
              "lose_hp" -> Effect.lose_hp("p", Quantity.literal(:hp, amount))
              "heal" -> Effect.heal("p", Quantity.literal(:hp, amount))
            end

          {next, _} = Program.run(s, effect)
          next
        end)

      initial =
        State.put_actor(initial, "p", %{State.actor!(initial, "p") | strength: 1, weak: 1})

      cost = c.cost |> Quantity.bind_targets(%{self: "p"}) |> Quantity.evaluate(initial)
      assert cost == example["cost"]
      action = Action.play_card(key, "e")
      assert action in CardPlay.legal_actions(initial, catalog, "p") == example["played"]

      next =
        if example["played"] do
          {next, trace} = CardPlay.play(initial, catalog, "p", action)

          assert CardPlay.preview(initial, catalog, "p", action) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        else
          initial
        end

      assert CombatStats.get(next, "p").hp_lost == example["hp_lost"]

      assert {State.actor!(next, "p").hp, State.actor!(next, "p").block,
              State.actor!(next, "p").energy, State.actor!(next, "p").weak} ==
               {example["player_hp"], example["block"], example["after_energy"], example["weak"]}

      assert {State.actor!(next, "e").hp, State.actor!(next, "e").block,
              State.actor!(next, "e").vulnerable} ==
               {example["hp"], example["enemy_block"], example["vulnerable"]}

      assert State.zones!(next, "p").hand == example["hand"]
      assert State.zones!(next, "p").discard == example["discard"]
      assert Codec.decode_state(Codec.encode_state(next)) == next
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end

    length(fixture["cases"])
  end
end
