defmodule Spire.HandOfGreedTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardMove,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.HandOfGreed

  test "live carried Gold changes the next hit and persists across payment and turn reset" do
    for {card, rich_damage} <- [{HandOfGreed.base(), 7}, {HandOfGreed.upgraded(), 9}] do
      catalog = Catalog.new(HandOfGreed.definitions(), %{"c" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6, gold: 9),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {first, _} = CardPlay.play(state, catalog, "p", Action.play_card("c", "e"))
      assert State.actor!(first, "e").hp == 96
      state = State.put_actor(first, "p", %{State.actor!(first, "p") | gold: 10})
      {state, _} = Program.run(state, CardMove.new("p", "c", :discard, :hand))
      {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("c", "e"))
      assert State.actor!(done, "e").hp == 96 - rich_damage
      assert State.actor!(done, "p").gold == 10
      assert State.actor!(done, "p").energy == 2

      rules = %{"e" => Program.sequence([])}

      combat =
        Combat.new(
          %{done | die: %Die{initial: 3, face: 3, locked: true}},
          catalog,
          "p",
          ["e"],
          rules,
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {next, _} = Combat.step(combat, :end_turn)
      assert next.turn == 2
      assert State.actor!(next.state, "p").gold == 10
      assert Codec.decode_combat(Codec.encode_combat(next)) == next

      assert HandOfGreed.definitions()
             |> Enum.all?(&(Spire.Content.BoardGame.Cards.fetch!(&1.key) == &1))

      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end
end
