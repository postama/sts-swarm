defmodule Spire.ShivSurrogateTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardFilter,
    CardHistory,
    CardPlay,
    Catalog,
    Codec,
    PowerChange,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "96 actual source debug-card plays preserve base/upgraded damage and explicit Exhaust" do
    assert Spire.CatalogFixture.verify(Cards.ShivSurrogate, "shiv_surrogate") == 96

    for card <- Cards.ShivSurrogate.definitions() do
      assert Cards.fetch!(card.key) == card
      refute card.copyable
      assert card.copyable_by_history
      assert card.tags == [:shiv]
      refute CardFilter.evaluate(CardFilter.replay_eligible(), card)
      assert CardFilter.evaluate(CardFilter.history_copy_eligible(), card)
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
      assert Codec.decode_card(Codec.encode_card(card)) == card
    end
  end

  test "Doppelganger can select the explicit nonphysical history exception without spending a Shiv token" do
    for {card, amount} <- [{Cards.ShivSurrogate.base(), 1}, {Cards.ShivSurrogate.upgraded(), 2}] do
      parent = Cards.Doppelganger.base()
      catalog = Catalog.new([parent, card], %{"doppel" => parent.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "q" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["doppel"]))
        |> State.put_zones("q", Zones.new())
        |> CardHistory.record("q", nil, card)

      state = Spire.Shivs.put(state, "p", 2)
      assert CardPlay.legal_actions(state, catalog, "p") == [Action.play_card("doppel", nil, 0)]

      {done, trace} =
        CardPlay.play(
          Codec.decode_state(Codec.encode_state(state)),
          catalog,
          "p",
          Action.play_card("doppel", nil, 0)
        )

      assert State.actor!(done, "e").hp == 100 - amount
      assert State.actor!(done, "p").energy == 3
      assert Spire.Shivs.count(done, "p") == 2
      assert State.zones!(done, "p").exhaust == ["doppel"]
      assert TurnStats.get(done, "p").cards_played == 2
      assert TurnStats.get(done, "p").attacks_played == 1
      assert CardHistory.last_match(done, "p", 0, catalog).card == card

      assert CardPlay.preview(state, catalog, "p", Action.play_card("doppel", nil, 0)) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "source surrogate tags do not turn a debug physical play into an Accuracy token hit" do
    card = Cards.ShivSurrogate.base()
    catalog = Catalog.new([card], %{"physical" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["physical"]))

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Accuracy.definition(),
          Quantity.literal(:count, 3)
        )
      )

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("physical", "e"))
    assert State.actor!(done, "e").hp == 99
    assert TurnStats.get(done, "p").cards_played == 1
    assert Spire.Shivs.count(done, "p") == 0
  end
end
