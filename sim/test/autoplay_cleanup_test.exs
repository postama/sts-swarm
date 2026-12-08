defmodule Spire.AutoplayCleanupTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Autoplay,
    CardMove,
    CardRef,
    Catalog,
    Codec,
    Effect,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "384 actual queued paths verify free/X payment, failures, Power exception and Daze cleanup" do
    assert Spire.QueuedPlayFixture.verify("queued_plays") == 384
  end

  test "Daze discards on ordinary autoplay and Exhausts with Havoc cleanup" do
    card = Cards.Dazed.base()
    catalog = Catalog.new([card], %{"d" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["d"], known_top: ["d"]))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FeelNoPain.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {discarded, _} = Program.run(state, Autoplay.draw_one("p"), catalog: catalog)
    assert State.zones!(discarded, "p").discard == ["d"]
    assert Reactions.available(discarded) == []

    {left, _} = Program.run(state, Autoplay.new("p", "d", :draw), catalog: catalog)
    assert State.zones!(left, "p").draw == ["d"]
    assert State.zones!(left, "p").playing == []

    havoc = Autoplay.draw_one("p", cleanup: :exhaust_unless_power)
    {done, _} = Program.run(state, havoc, catalog: catalog)
    assert State.zones!(done, "p").supply == ["d"]
    assert TurnStats.get(done, "p").cards_played == 0
    assert State.actor!(done, "p").block == 0
    [id] = Reactions.available(done)
    {resolved, _} = Reactions.resolve(done, id)
    assert State.actor!(resolved, "p").block == 1
    assert Codec.decode_card(Codec.encode_card(card)) == card
  end

  test "Distilled Chaos discards Daze and Exhausts playable Slimed" do
    alias Spire.Content.BoardGame.Potions.DistilledChaos

    cards = [Cards.Dazed.base(), Cards.Slimed.base()]
    catalog = Catalog.new(cards, %{"d" => "BGDazed", "s" => "BGSlimed"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["s", "d"], known_top: ["d", "s"]))

    {choice, _} =
      Program.run(state, Program.bind_targets(DistilledChaos.definition().body, %{self: "p"}),
        catalog: catalog
      )

    {done, _} = Spire.Choices.resolve(choice, 0, catalog: catalog)
    assert State.zones!(done, "p").discard == ["d"]
    assert State.zones!(done, "p").supply == ["s"]
    assert TurnStats.get(done, "p").cards_played == 1
  end

  test "Wrist Blade checks the effective fixed cost of autoplayed attacks" do
    alias Spire.Relic
    alias Spire.Content.BoardGame.Relics.WristBlade

    card = Cards.Bludgeon.base()
    catalog = Catalog.new([card], %{"attack" => card.key})

    for {discount, damage} <- [{0, 7}, {3, 8}] do
      discounts = if discount > 0, do: %{"attack" => discount}, else: %{}

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["attack"], cost_discounts: discounts))
        |> Relic.install("p", WristBlade.definition())

      {done, _} = Program.run(state, Autoplay.new("p", "attack", :hand), catalog: catalog)
      assert State.actor!(done, "e").hp == 100 - damage
      assert State.actor!(done, "p").energy == 0
    end
  end

  test "a mandatory callback that moves the drawn copy away prevents a second play or movement" do
    callback = CardMove.new(Target.relative(:self), CardRef.relative(:source), :hand, :discard)

    body = Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))

    card =
      Spire.Card.new(
        "moving",
        Quantity.literal(:energy, 0),
        :skill,
        body,
        on_draw: callback
      )

    catalog = Catalog.new([card], %{"c" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["c"], known_top: ["c"]))

    state =
      Reactions.register(
        state,
        "later",
        Trigger.new(:card_drawn, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
      )

    {done, _} = Program.run(state, Autoplay.draw_one("p"), catalog: catalog)
    assert State.zones!(done, "p").discard == ["c"]
    assert State.actor!(done, "p").block == 0
    assert State.actor!(done, "p").energy == 0
    assert length(Reactions.available(done)) == 1
  end
end
