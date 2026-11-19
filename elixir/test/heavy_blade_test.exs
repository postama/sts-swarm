defmodule Spire.HeavyBladeTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Codec, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.HeavyBlade
  @fixtures __DIR__ |> Path.join("fixtures/heavy_blade.json") |> File.read!() |> :json.decode()

  test "base and upgrade match Python across Strength, Weak, Vulnerable and Block" do
    for example <- @fixtures["cases"] do
      card = Cards.fetch!(example["key"])
      catalog = Catalog.new(Cards.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "player" =>
            Actor.new(:player, 30, 30,
              energy: 3,
              strength: example["strength"],
              weak: example["weak"]
            ),
          "enemy" =>
            Actor.new(:enemy, 100, 100,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })
        |> State.put_zones("player", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy", "enemy")
      {next, trace} = CardPlay.play(state, catalog, "player", action)
      player = State.actor!(next, "player")
      enemy = State.actor!(next, "enemy")

      assert {enemy.hp, enemy.block, enemy.vulnerable} ==
               {example["after_hp"], example["after_block"], example["after_vulnerable"]}

      assert {player.strength, player.weak, player.energy} ==
               {example["after_strength"], example["after_weak"], example["after_energy"]}

      assert State.zones!(next, "player").discard == ["copy"]

      assert CardPlay.preview(state, catalog, "player", action) == %{
               observation: State.observe(next),
               trace: trace
             }

      assert State.actor!(state, "player").strength == example["strength"]
    end
  end

  test "printed base and reference upgrade share ordinary hit arithmetic and explicit metadata" do
    base = HeavyBlade.base()
    upgraded = HeavyBlade.upgraded()
    assert base.cost.expression == {:literal, 2}
    assert base.kind == :attack
    assert base.rarity == :common
    assert base.character == :ironclad
    assert Card.upgraded(base) == upgraded
    assert upgraded.upgrade == nil
    assert Codec.decode_card(Codec.encode_card(base)) == base
    base_mechanics = Card.mechanics(base)
    assert base_mechanics.body.op == :hits
    [base_amount] = base_mechanics.body.amounts
    assert base_amount.left.value == 3
    assert base_amount.right.input.factor == 2
    assert base_amount.right.input.input.resource == :strength
    assert Card.mechanics(upgraded).body.amounts |> hd() |> get_in([:right, :input, :factor]) == 4

    assert Card.mechanics(%{base | key: "renamed", upgrade: %{upgraded | key: "renamed+"}}) ==
             base_mechanics
  end
end
