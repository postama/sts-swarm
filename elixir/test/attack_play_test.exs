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

  test "Attack retaliation captures one amount across repeated targets and a worker exchange" do
    hit = Program.hits("p", ["e"], [Quantity.literal(:damage, 2)])
    choice = Spire.ChooseEnemy.new("p", :enemy, hit)

    attack =
      Card.new("attack", Quantity.literal(:energy, 0), :attack, Program.sequence([hit, choice]))

    catalog = Catalog.new([attack], %{"attack" => attack.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 1),
        "e" => Actor.new(:enemy, 4, 4),
        "ally" => Actor.new(:enemy, 4, 4)
      })
      |> State.put_zones("p", Zones.new(hand: ["attack"]))

    retaliation = Spire.AttackRetaliation.new(Quantity.literal(:damage, 2))
    rule = Spire.Power.new("defence", [], attack_retaliation: retaliation)
    grant = Spire.PowerChange.new(:apply_power, "e", rule, Quantity.literal(:count, 1))
    {state, _} = Program.run(state, grant)

    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("attack"))
    assert [%{retaliations: %{"e" => 2}}] = waiting.play_stack
    assert Reactions.available(waiting) == []
    waiting = waiting |> Codec.encode_state() |> Codec.decode_state()
    {done, _} = Spire.Choices.resolve(waiting, "e", combat: true)
    assert State.actor!(done, "e").hp == 0
    assert done.play_stack == []
    assert [reaction] = Reactions.available(done)
    {done, _} = Reactions.resolve(done, reaction)
    assert %{hp: 9, block: 0} = State.actor!(done, "p")

    duel = State.put_actor(state, "ally", Actor.new(:enemy, 0, 4))

    {done, _} =
      Program.run(duel, VirtualAttack.new("p", Program.sequence([hit, hit])), combat: true)

    assert State.outcome(done) == :won
    assert Reactions.available(done) == []
  end
end
