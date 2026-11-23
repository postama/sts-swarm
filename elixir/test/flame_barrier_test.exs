defmodule Spire.FlameBarrierTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "1536 actual source plays verify each enemy's hit count, Block, modifiers, Dexterity and payment" do
    assert Spire.IntentFixture.verify("flame_barrier", Cards.FlameBarrier) == 1536

    for card <- Cards.FlameBarrier.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "damage resolves now, creates no Attack hits, and physical cleanup completes even on victory" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2, strength: 8, weak: 1),
        "e" => Actor.new(:enemy, 2, 2, vulnerable: 1, weak: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["card"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Envenom.definition(),
          Quantity.literal(:count, 1)
        )
      )

    hit = Program.hits("e", ["p"], List.duplicate(Quantity.literal(:damage, 0), 4))
    catalog = Catalog.new(Cards.FlameBarrier.definitions(), %{"card" => "BGFlame Barrier"})
    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => hit}, phase: :play, turn: 1)
    {done, trace} = Combat.step(combat, {:play, Action.play_card("card")})
    assert done.phase == :won
    assert State.actor!(done.state, "e").hp == 0
    assert State.actor!(done.state, "p").block == 3
    assert State.actor!(done.state, "p").weak == 1
    assert State.zones!(done.state, "p").discard == ["card"]
    assert done.state.reactions.pending == []
    assert Enum.count(trace, &(&1.op == :damage)) == 2
    refute Enum.any?(trace, &(&1.op in [:hit, :attack_cleanup]))
    assert Spire.Poison.count(done.state, "e") == 0
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end
end
