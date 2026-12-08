defmodule Spire.CardCopyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardCopy,
    CardCost,
    CardFilter,
    Catalog,
    Choices,
    Codec,
    Condition,
    Effect,
    PowerChange,
    Program,
    Quantity,
    State,
    Target,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp state(zones) do
    State.new(%{
      "p" => Actor.new(:player, 10, 10, energy: 3, miracles: 2),
      "e" => Actor.new(:enemy, 20, 20),
      "other" => Actor.new(:enemy, 20, 20)
    })
    |> State.put_zones("p", zones)
  end

  defp attack do
    body =
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, 3)
      ])

    Card.new("attack", Quantity.literal(:energy, 2), :attack, body, target: :enemy)
  end

  test "108 actual source transient copies verify fixed costs, modifiers, destinations, draws and eligibility" do
    assert Spire.CardCopyFixture.verify("card_copies") == 108
  end

  test "fresh target choice costs no Energy or Miracle, leaves the original, and cannot be copied again" do
    catalog = Catalog.new([attack()], %{"original" => "attack"})
    initial = state(Zones.new(playing: ["original"]))
    rule = CardCopy.new("p", "original")
    {waiting, _} = Program.run(initial, rule, catalog: catalog)
    assert Choices.available(waiting) == ["e", "other"]
    assert State.zones!(waiting, "p").playing == ["original"]
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "other")
    assert State.actor!(done, "e").hp == 20
    assert State.actor!(done, "other").hp == 17
    assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} == {3, 2}
    assert State.zones!(done, "p").playing == ["original"]
    assert done.card_copies == %{}
    [copy] = Map.keys(done.card_instances)
    definition = Catalog.card!(catalog, done, copy)
    refute definition.copyable
    refute definition.copyable_by_history
    refute CardFilter.evaluate(CardFilter.history_copy_eligible(), definition)
    returned = State.put_zones(done, "p", %{State.zones!(done, "p") | hand: [copy]})

    {blocked, trace} =
      Program.run(returned, CardCopy.new("p", copy, eligibility: CardFilter.all([])),
        catalog: catalog
      )

    assert blocked == returned
    assert hd(trace).reason == :ineligible
  end

  test "a nested Scry choice keeps the original aside and serializes the transient copy's finish" do
    card = Cards.ThirdEye.base()
    tail = Card.new("tail", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([card, tail], %{"original" => card.key, "tail" => "tail"})
    initial = state(Zones.new(playing: ["original"], draw: ["tail"]))
    {waiting, _} = Program.run(initial, CardCopy.new("p", "original"), catalog: catalog)
    [copy] = Map.keys(waiting.card_copies)
    assert Enum.sort(State.zones!(waiting, "p").playing) == Enum.sort([copy, "original"])
    assert State.observe(waiting).card_copies[copy] == %{owner: "p", source: "original"}
    {done, _} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), [])
    assert State.actor!(done, "p").block == 2
    assert State.zones!(done, "p").playing == ["original"]
    assert State.zones!(done, "p").draw == ["tail"]
    assert State.zones!(done, "p").discard == []
    assert done.card_copies == %{}
    assert TurnStats.get(done, "p").cards_played == 1
  end

  test "X and retained inputs are explicit inherited quantities and copies are not manual plays" do
    own = Target.relative(:self)

    amount =
      Quantity.add(
        Quantity.as(:block, Quantity.played_card(:x_energy)),
        Quantity.as(:block, Quantity.scale(Quantity.played_card(:retained_last_turn), 2))
      )

    amount = Quantity.add(amount, Quantity.as(:block, Quantity.played_card(:manual_play)))
    body = Effect.gain_card_block(own, amount)
    card = Card.new("x", CardCost.x(), :skill, body)
    catalog = Catalog.new([card], %{"original" => card.key})
    initial = state(Zones.new(playing: ["original"]))

    rule =
      CardCopy.new(own, Spire.CardRef.relative(:source),
        x_energy: Quantity.played_card(:x_energy),
        retained_last_turn: Quantity.played_card(:retained_last_turn)
      )
      |> Program.bind_targets(%{self: "p", source_card: "original"})
      |> Program.bind_context(%{x_energy: 4, retained_last_turn: 1})

    {done, _} = Program.run(initial, rule, catalog: catalog)
    assert State.actor!(done, "p").block == 6
    assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} == {3, 2}
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
  end

  test "vanishing an Exhaust copy does not Exhaust the physical original or consume its destination" do
    body = Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, 2))
    card = Card.new("exhaust", Quantity.literal(:energy, 2), :skill, body, destination: :exhaust)
    catalog = Catalog.new([card], %{"original" => card.key})
    initial = state(Zones.new(playing: ["original"]))

    {initial, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FeelNoPain.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {done, _} = Program.run(initial, CardCopy.new("p", "original"), catalog: catalog)
    assert State.actor!(done, "p").block == 2
    assert State.zones!(done, "p").playing == ["original"]
    assert State.zones!(done, "p").exhaust == []
    assert done.reactions.pending == []
    assert TurnStats.get(done, "p").cards_exhausted == 0
  end

  test "unplayable conditions and global no-play restrictions suppress a copy, and unknown sources stay hidden" do
    own = Target.relative(:self)

    condition =
      Condition.compare(:eq, Quantity.resource(own, :draw_count), Quantity.literal(:count, 0))

    body = Effect.gain_block(own, Quantity.literal(:block, 2))

    card =
      Card.new("conditional", Quantity.literal(:energy, 2), :skill, body,
        play_condition: condition
      )

    catalog = Catalog.new([card, attack()], %{"original" => card.key, "tail" => "attack"})
    initial = state(Zones.new(discard: ["original"], draw: ["tail"]))
    {done, trace} = Program.run(initial, CardCopy.new("p", "original"), catalog: catalog)
    assert State.actor!(done, "p").block == 0
    assert TurnStats.get(done, "p").cards_played == 0
    assert done == initial
    assert hd(trace).reason == :hand_requirement

    {blocked, _} =
      PowerChange.resolve(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Conclusion.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {unchanged, trace} = Program.run(blocked, CardCopy.new("p", "original"), catalog: catalog)
    assert unchanged == blocked
    assert hd(trace).reason == :card_play_blocked
    unknown = State.put_zones(initial, "p", Zones.new(draw: ["original"]))
    preview = Program.preview(unknown, CardCopy.new("p", "original"), catalog: catalog)
    assert preview.status == :requires_chance
    assert preview.blocked_effect.unknown_source
    assert preview.trace == []
  end

  test "final victory still removes the transient copy and records its completed Attack" do
    catalog = Catalog.new([attack()], %{"original" => "attack"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 1, 1)})
      |> State.put_zones("p", Zones.new(playing: ["original"]))

    {done, _} =
      Program.run(initial, CardCopy.new("p", "original"), catalog: catalog, combat: true)

    assert State.outcome(done) == :won
    assert State.zones!(done, "p").playing == ["original"]
    assert done.card_copies == %{}
    assert TurnStats.get(done, "p").attacks_played == 1
    assert Codec.decode_state(Codec.encode_state(done)) == done
  end
end
