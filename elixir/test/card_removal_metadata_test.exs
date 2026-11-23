defmodule Spire.CardRemovalMetadataTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    CardFilter,
    CardMove,
    Catalog,
    Codec,
    Effect,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  test "permanent removal properties survive definitions and traits without blocking combat Exhaust" do
    loss = Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 2))

    card =
      Card.new("probe", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
        playable: false,
        purgeable: false,
        on_master_deck_remove: loss
      )

    assert Codec.decode_card(Codec.encode_card(card)) == card
    assert Card.mechanics(card).on_master_deck_remove == Program.mechanics(loss)
    refute CardFilter.evaluate(CardFilter.flag(:purgeable), card)
    assert Card.mechanics(%{card | key: "renamed"}) == Card.mechanics(card)
    catalog = Catalog.new([card], %{"physical" => card.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 5),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["physical"]))

    {done, _} =
      Program.run(state, CardMove.new("p", "physical", :hand, :exhaust), catalog: catalog)

    assert State.zones!(done, "p").exhaust == ["physical"]
    assert State.actor!(done, "p").hp == 10
    assert State.actor!(done, "p").block == 5
    assert Codec.decode_catalog(Codec.encode_catalog(catalog)) == catalog

    assert_raise ArgumentError, fn ->
      Card.new("bad", Quantity.literal(:energy, 0), :curse, Program.sequence([]), purgeable: 1)
    end

    # This is definition data. No Run/removal transition or combat-removal callback is introduced.
  end
end
