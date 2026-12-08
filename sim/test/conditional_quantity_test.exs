defmodule Spire.ConditionalQuantityTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  defp state(options \\ []),
    do:
      State.new(%{"p" => Actor.new(:player, 10, 10, options), "e" => Actor.new(:enemy, 20, 20)})
      |> State.put_zones("p", Zones.new())

  test "typed branches read live resources through the same effect resolver and codec" do
    condition = Condition.compare(:lt, Quantity.resource("p", :hp), Quantity.literal(:hp, 5))

    amount =
      Quantity.conditional(condition, Quantity.literal(:energy, 2), Quantity.literal(:energy, 0))

    rule =
      Program.sequence([
        Effect.lose_hp("p", Quantity.literal(:hp, 7)),
        Effect.spend_energy("p", amount)
      ])

    initial = state(energy: 3)
    {next, trace} = Program.run(initial, rule)
    assert State.actor!(next, "p").energy == 1
    assert Program.preview(initial, rule) == %{observation: State.observe(next), trace: trace}
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    assert Program.mechanics(rule).effects |> List.last() |> get_in([:amount, :condition, :op]) ==
             :lt
  end

  test "legal actions and payment evaluate one conditional Energy cost before printed HP loss" do
    own = Target.relative(:self)
    condition = Condition.compare(:lt, Quantity.resource(own, :hp), Quantity.literal(:hp, 5))

    cost =
      Quantity.conditional(condition, Quantity.literal(:energy, 2), Quantity.literal(:energy, 0))

    c = Card.new("state-cost", cost, :skill, Effect.lose_hp(own, Quantity.literal(:hp, 7)))
    catalog = Catalog.new([c], %{"a" => c.key, "b" => c.key})
    initial = state() |> State.put_zones("p", Zones.new(hand: ["a", "b"]))
    assert Action.play_card("a") in CardPlay.legal_actions(initial, catalog, "p")
    {next, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    assert State.actor!(next, "p").energy == 0
    assert CardPlay.legal_actions(next, catalog, "p") == []

    assert CardPlay.preview(initial, catalog, "p", Action.play_card("a")) == %{
             observation: State.observe(next),
             trace: trace
           }

    assert Codec.decode_card(Codec.encode_card(c)) == c
  end

  test "conditional cost predicates bind played-card snapshots before hand memory is cleared" do
    retained =
      Condition.compare(
        :eq,
        Quantity.played_card(:retained_last_turn),
        Quantity.literal(:count, 1)
      )

    cost =
      Quantity.conditional(retained, Quantity.literal(:energy, 0), Quantity.literal(:energy, 2))

    c = Card.new("retained-cost", cost, :skill, Program.sequence([]))
    catalog = Catalog.new([c], %{"a" => c.key, "b" => c.key})
    initial = state() |> State.put_zones("p", Zones.new(hand: ["a", "b"], retained: ["a"]))
    assert CardPlay.legal_actions(initial, catalog, "p") == [Action.play_card("a")]
    {next, _} = CardPlay.play(initial, catalog, "p", Action.play_card("a"))
    assert State.zones!(next, "p").retained == []
    assert State.actor!(next, "p").energy == 0
  end

  test "event-amount predicates snapshot the event and mixed branch units are rejected" do
    condition = Condition.compare(:gte, Quantity.event_amount(:hp), Quantity.literal(:hp, 2))

    amount =
      Quantity.conditional(condition, Quantity.literal(:energy, 2), Quantity.literal(:energy, 1))

    s =
      state()
      |> Reactions.register("amount", Trigger.new(:hp_lost, Effect.gain_energy("p", amount)))

    {queued, _} = Program.run(s, Effect.lose_hp("p", Quantity.literal(:hp, 2)))
    [id] = Reactions.available(queued)
    {next, _} = Reactions.resolve(queued, id)
    assert State.actor!(next, "p").energy == 2
    assert Codec.decode_state(Codec.encode_state(queued)) == queued

    assert_raise FunctionClauseError, fn ->
      apply(Quantity, :conditional, [
        condition,
        Quantity.literal(:energy, 1),
        Quantity.literal(:block, 1)
      ])
    end
  end
end
