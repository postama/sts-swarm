defmodule Spire.AttackPlayTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    VirtualAttack,
    Zones
  }

  test "Attack HP-loss facts distinguish physical Attacks, Skills, direct damage and virtual Attacks" do
    quantity = Quantity.literal(:damage, 2)
    hit = Program.hits("p", ["e"], [quantity, quantity])
    attack = Card.new("attack", Quantity.literal(:energy, 0), :attack, hit)
    skill = Card.new("skill", Quantity.literal(:energy, 0), :skill, hit)
    catalog = Catalog.new([attack, skill], %{"attack" => attack.key, "skill" => skill.key})

    trigger =
      Trigger.new(:attack_hit_hp_lost, Effect.gain_block("p", Quantity.literal(:block, 1)),
        actor: "e"
      )

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20, block: 2)})
      |> State.put_zones("p", Zones.new(hand: ["attack", "skill"]))
      |> Reactions.register("hp-lost", trigger)

    {after_attack, _} = CardPlay.play(state, catalog, "p", Action.play_card("attack"))
    after_attack = after_attack |> Codec.encode_state() |> Codec.decode_state()
    assert [_] = Reactions.available(after_attack)
    assert after_attack.play_stack == []

    {after_skill, _} = CardPlay.play(state, catalog, "p", Action.play_card("skill"))
    assert Reactions.available(after_skill) == []
    {after_direct, _} = Program.run(state, Effect.damage("e", quantity))
    assert Reactions.available(after_direct) == []

    {after_virtual, _} = Program.run(state, VirtualAttack.new("p", hit))
    assert [_] = Reactions.available(after_virtual)
    assert after_virtual.play_stack == []
  end
end
