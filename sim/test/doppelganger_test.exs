defmodule Spire.DoppelgangerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardHistory,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    CombatStats,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  defp initial(card, history) do
    catalog = Catalog.new([card, history], %{"doppel" => card.key, "past" => history.key})

    state =
      State.new(%{
        "silent" => Actor.new(:player, 10, 10, energy: 6),
        "other" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("silent", Zones.new(hand: ["doppel"]))
      |> State.put_zones("other", Zones.new(discard: ["past"]))
      |> CardHistory.record("other", "past", history)

    {state, catalog}
  end

  test "216 actual source parent plays cover legal matching, copy effects, X payment and both cleanup destinations" do
    assert Spire.CardCopyFixture.verify("doppelganger", history: true) == 216

    for card <- Cards.Doppelganger.definitions() do
      assert Cards.fetch!(card.key) == card
      assert card.character == :silent
      assert card.rarity == :rare
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    end
  end

  test "Blood for Blood cost belongs to the Silent, regardless of its original player's HP loss" do
    for card <- Cards.Doppelganger.definitions(),
        original_hurt <- [0, 1],
        silent_hurt <- [0, 1] do
      {state, catalog} = initial(card, Cards.BloodForBlood.base())

      state = %{
        state
        | combat_stats: %{
            "silent" => %CombatStats{hp_lost: silent_hurt},
            "other" => %CombatStats{hp_lost: original_hurt}
          }
      }

      cost = if silent_hurt == 1, do: 1, else: 3

      assert CardPlay.legal_actions(state, catalog, "silent") == [
               Action.play_card("doppel", nil, cost)
             ]

      {done, trace} =
        CardPlay.play(
          Codec.decode_state(Codec.encode_state(state)),
          catalog,
          "silent",
          Action.play_card("doppel", nil, cost)
        )

      assert State.actor!(done, "silent").energy == 6 - cost
      assert State.actor!(done, "e").hp == 96
      assert State.zones!(done, "other").discard == ["past"]
      assert Map.fetch!(State.zones!(done, "silent"), card.destination) == ["doppel"]

      assert CardPlay.preview(state, catalog, "silent", Action.play_card("doppel", nil, cost)) ==
               %{observation: State.observe(done), trace: trace}

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "copied Third Eye completes its Scry choice before Doppelganger Exhausts" do
    {state, catalog} = initial(Cards.Doppelganger.base(), Cards.ThirdEye.base())

    state =
      State.put_zones(
        state,
        "silent",
        Zones.new(hand: ["doppel"], draw: ["peek"], known_top: ["peek"])
      )

    idle =
      Card.new("idle", Spire.Quantity.literal(:energy, 0), :skill, Spire.Program.sequence([]))

    catalog = %{
      catalog
      | definitions: Map.put(catalog.definitions, idle.key, idle),
        copies: Map.put(catalog.copies, "peek", idle.key)
    }

    {waiting, _} =
      CardPlay.play(state, catalog, "silent", Action.play_card("doppel", nil, 1))

    assert waiting.pending_choice != nil
    assert State.zones!(waiting, "silent").exhaust == []

    {done, _} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["peek"], combat: true)

    assert State.zones!(done, "silent").exhaust == ["doppel"]
    assert State.zones!(done, "silent").discard == ["peek"]
    assert State.actor!(done, "silent").block == 2
    assert done.card_copies == %{}
  end
end
