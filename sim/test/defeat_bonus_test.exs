defmodule Spire.DefeatBonusTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, DefeatBonus, Effect, Program, Quantity, State}

  test "768 actual source plays cover lethal/nonlethal/blocked hits, modifiers, cap, minions and victory" do
    assert Spire.DefeatBonusFixture.verify("defeat_bonuses") == 768
  end

  test "the killing hit awards its atomic benefit at final victory, then remaining ordinary text stops" do
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 3, 3)})

    rule =
      DefeatBonus.new(
        "p",
        "e",
        Quantity.literal(:damage, 3),
        Effect.gain_strength("p", Quantity.literal(:strength, 2))
      )

    sequence = Program.sequence([rule, Effect.gain_block("p", Quantity.literal(:block, 5))])
    {done, trace} = Program.run(state, sequence, combat: true)
    assert State.outcome(done) == :won
    assert State.actor!(done, "p").strength == 2
    assert State.actor!(done, "p").block == 0
    assert Enum.count(trace, &(&1.op == :hit and &1.defeated)) == 1
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    assert Program.preview(state, sequence, combat: true) == %{
             observation: State.observe(done),
             trace: trace
           }
  end

  test "eligibility snapshots before the hit and only that hit's fresh defeat qualifies" do
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 1, 3)})
    condition = Condition.compare(:eq, Quantity.resource("e", :hp), Quantity.literal(:hp, 1))
    bonus = Effect.gain_strength("p", Quantity.literal(:strength, 1))
    rule = DefeatBonus.new("p", "e", Quantity.literal(:damage, 1), bonus, condition: condition)
    {done, _} = Program.run(state, rule)
    assert State.actor!(done, "p").strength == 1
    dead = State.put_actor(state, "e", %{State.actor!(state, "e") | hp: 0})
    {unchanged, _} = Program.run(dead, rule)
    assert State.actor!(unchanged, "p").strength == 0

    assert_raise ArgumentError, fn ->
      DefeatBonus.new(
        "p",
        "e",
        Quantity.literal(:damage, 1),
        Effect.damage("p", Quantity.literal(:damage, 1))
      )
    end

    assert_raise ArgumentError, fn ->
      DefeatBonus.new(
        "p",
        "e",
        Quantity.literal(:damage, 1),
        Effect.gain_strength("e", Quantity.literal(:strength, 1))
      )
    end
  end

  test "ordinary scoped card bonuses still modify the wrapped hit before its outcome is tested" do
    own = Spire.Target.relative(:self)
    target = Spire.Target.relative(:target)
    bonus = Effect.gain_strength(own, Quantity.literal(:strength, 1))
    body = DefeatBonus.new(own, target, Quantity.literal(:damage, 1), bonus)

    card =
      Spire.Card.new("probe", Quantity.literal(:energy, 0), :attack, body,
        target: :enemy,
        tags: [:starter_strike]
      )

    catalog = Spire.Catalog.new([card], %{"c" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 2, 2)})
      |> State.put_zones("p", Spire.Zones.new(hand: ["c"]))

    power = Spire.Content.BoardGame.Powers.Apotheosis.definition()

    {state, _} =
      Spire.PowerChange.resolve(
        state,
        Spire.PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, 1))
      )

    {done, trace} = Spire.CardPlay.play(state, catalog, "p", Spire.Action.play_card("c", "e"))
    assert State.actor!(done, "e").hp == 0
    assert State.actor!(done, "p").strength == 1
    [hit] = Enum.filter(trace, &(&1.op == :hit))
    assert hit.base_amount == 2
    assert hit.strength_bonus == 0
    assert Codec.decode_card(Codec.encode_card(card)) == card
  end
end
