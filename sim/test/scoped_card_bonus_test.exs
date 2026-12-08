defmodule Spire.ScopedCardBonusTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardBonus,
    CardFilter,
    CardPlay,
    Catalog,
    Codec,
    Power,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    VirtualAttack,
    Zones
  }

  defp power do
    Power.new("scoped-probe", [],
      card_bonuses: [
        CardBonus.new(
          CardFilter.tag(:starter_strike),
          Quantity.as(:damage, Quantity.power(:stacks))
        ),
        CardBonus.new(
          CardFilter.tag(:starter_defend),
          Quantity.as(:block, Quantity.power(:stacks))
        )
      ]
    )
  end

  defp initial do
    State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
  end

  test "960 actual Python plays verify scoped two-hit and two-Block grants, caps and modifiers" do
    assert Spire.ScopedCardBonusFixture.verify(power(), "scoped_card_bonuses") == 960
    assert Power.mechanics(%{power() | key: "renamed"}) == Power.mechanics(power())
  end

  test "live bonuses can start and stop within the same card's printed sequence" do
    own = Target.relative(:self)
    hit = Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)])

    body =
      Program.sequence([
        PowerChange.new(:apply_power, own, power(), Quantity.literal(:count, 2)),
        hit,
        PowerChange.new(:remove_power, own, power(), Quantity.literal(:count, 2)),
        hit
      ])

    card =
      Card.new("live", Quantity.literal(:energy, 0), :attack, body,
        target: :enemy,
        tags: [:starter_strike]
      )

    catalog = Catalog.new([card], %{"c" => "live"})
    initial = State.put_zones(initial(), "p", Zones.new(hand: ["c"]))
    {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("c", "e"))
    assert State.actor!(done, "e").hp == 96
    assert Enum.map(Enum.filter(trace, &(&1.op == :hit)), & &1.base_amount) == [3, 1]
    assert done.powers == %{}
  end

  test "nested physical plays own their traits and virtual Attacks do not inherit the parent card" do
    own = Target.relative(:self)
    hit = Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)])
    child = Card.new("child", Quantity.literal(:energy, 0), :attack, hit, target: :enemy)

    body =
      Program.sequence([
        hit,
        Autoplay.new(own, "child-copy", :hand, target: Target.relative(:target)),
        VirtualAttack.new(own, hit)
      ])

    parent =
      Card.new("parent", Quantity.literal(:energy, 0), :attack, body,
        target: :enemy,
        tags: [:starter_strike]
      )

    catalog = Catalog.new([parent, child], %{"parent-copy" => "parent", "child-copy" => "child"})
    state = State.put_zones(initial(), "p", Zones.new(hand: ["parent-copy", "child-copy"]))

    {state, _} =
      Program.run(state, PowerChange.new(:apply_power, "p", power(), Quantity.literal(:count, 2)))

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("parent-copy", "e"))
    assert State.actor!(done, "e").hp == 95
    assert State.zones!(done, "p").discard == ["child-copy", "parent-copy"]
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end

  test "combat item card rules and hit bonuses resolve through ordinary card play" do
    own = Target.relative(:self)
    play_rule = Spire.CardPlayRule.new(CardFilter.flag(:contains_strike), cost: :free, consume: 1)

    relic = Power.new("strike rule", [], card_rules: [play_rule])

    bonus =
      Power.new("strike bonus", [],
        card_bonuses: [
          CardBonus.new(CardFilter.flag(:contains_strike), Quantity.literal(:damage, 2))
        ],
        hit_bonuses: [Spire.HitBonus.new(Spire.Condition.all([]), Quantity.literal(:damage, 1))]
      )

    strike =
      Card.new(
        "strike",
        Quantity.literal(:energy, 1),
        :attack,
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)]),
        target: :enemy,
        contains_strike: true
      )

    catalog = Catalog.new([strike], %{"a" => "strike", "b" => "strike"})
    state = State.put_zones(initial(), "p", Zones.new(hand: ["a", "b"]))
    {state, _} = PowerChange.install_item(state, "p", :relic, "waiver", relic)
    {state, _} = PowerChange.install_item(state, "p", :relic, "bonus", bonus)
    assert Codec.decode_state(Codec.encode_state(state)) == state

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("a", "e"))
    assert State.actor!(done, "e").hp == 96
    assert CardPlay.legal_actions(done, catalog, "p") == []
    assert State.zones!(done, "p").powers == []
  end

  test "traits contain no identity and incompatible bonus units are rejected" do
    card =
      Card.new("one", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        tags: [:starter_defend]
      )

    traits = CardFilter.traits(card)
    assert traits == CardFilter.traits(%{card | key: "different"})
    quantity = Quantity.card_bonus("p", traits, :block)

    assert Codec.decode_rule(Codec.encode_rule(Spire.Effect.gain_block("p", quantity))) ==
             Spire.Effect.gain_block("p", quantity)

    assert_raise FunctionClauseError, fn ->
      CardBonus.new(CardFilter.kind(:skill), Quantity.literal(:energy, 1))
    end

    assert_raise ArgumentError, fn ->
      Quantity.card_bonus("p", Map.put(traits, :key, "secret"), :block)
    end
  end
end
