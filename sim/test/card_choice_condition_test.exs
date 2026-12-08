defmodule Spire.CardChoiceConditionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    CardRef,
    CardRetention,
    Catalog,
    ChooseCards,
    Choices,
    Codec,
    Condition,
    Power,
    Program,
    Quantity,
    State,
    Target,
    Trigger,
    Zones
  }

  def retention_power do
    own = Target.relative(:self)
    chosen = CardRef.relative(:chosen)

    body =
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.power(:stacks),
        CardRetention.new(own, chosen),
        filter: CardFilter.negate(CardFilter.flag(:retain)),
        condition: Condition.negate(Condition.card_retention_granted(own, chosen))
      )

    Power.new("probe", [Trigger.new(:turn_end, body, actor: own)])
  end

  test "48 actual source scenarios verify live exclusions, all legal subsets and final retention boundaries" do
    assert Spire.RetentionChoiceFixture.verify(retention_power(), "retention_choice") == 48
  end

  test "candidate state conditions bind physical copies and reject stale exchanged snapshots" do
    own = Target.relative(:self)
    chosen = CardRef.relative(:chosen)

    choice =
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.literal(:count, 2),
        CardRetention.new(own, chosen),
        condition: Condition.negate(Condition.card_retention_granted(own, chosen))
      )

    card = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card], %{"a" => "idle", "b" => "idle"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"], retain_grants: ["a"]))

    choice = Program.bind_targets(choice, %{self: "p"})
    {waiting, _} = Program.run(state, choice, catalog: catalog)
    assert Choices.available(waiting) == [[], ["b"]]
    assert Codec.decode_rule(Codec.encode_rule(choice)) == choice
    assert Codec.decode_state(Codec.encode_state(waiting)) == waiting
    stale = State.put_zones(waiting, "p", Zones.new(hand: ["a", "b"], retain_grants: ["a", "b"]))
    assert_raise ArgumentError, fn -> Choices.resolve(stale, ["b"]) end
    {done, _} = Choices.resolve(waiting, ["b"])
    assert State.zones!(done, "p").retain_grants == ["a", "b"]
  end
end
