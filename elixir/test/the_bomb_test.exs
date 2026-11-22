defmodule Spire.TheBombTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual source plays verify delayed damage against four enemies with modifiers and Block" do
    assert Spire.TimedCardFixture.verify(Cards.TheBomb, "the_bomb") == 32
    for card <- Cards.TheBomb.definitions(), do: assert(Cards.fetch!(card.key) == card)
    for power <- Powers.TheBomb.definitions(), do: assert(Powers.fetch!(power.key) == power)
  end

  test "played round counts, lethal detonation cleans up and skips Burn and other abilities" do
    for card <- Cards.TheBomb.definitions() do
      catalog = Catalog.new(Cards.definitions(), %{"bomb" => card.key, "burn" => "BGBurn"})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 5, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["bomb"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {combat, _} = Combat.step(combat, {:play, Action.play_card("bomb")})

      ready =
        Enum.reduce(1..2, combat, fn _, current ->
          {waiting, _} = Combat.step(current, :end_turn)
          [id] = Reactions.available(waiting.state)
          {ready, _} = Combat.step(waiting, {:reaction, id})
          assert State.actor!(ready.state, "e").hp == 5
          assert State.zones!(ready.state, "p").powers == ["bomb"]
          ready
        end)

      # The third end window includes an unrelated dangerous callback.
      state =
        State.put_zones(ready.state, "p", %{State.zones!(ready.state, "p") | hand: ["burn"]})

      state =
        Reactions.register(
          state,
          "later-loss",
          Trigger.new(:turn_end, Effect.lose_hp("p", Quantity.literal(:hp, 5)))
        )

      ready = %{ready | state: state}
      hp = State.actor!(state, "p").hp
      {waiting, _} = Combat.step(ready, :end_turn)
      bomb = Enum.find(waiting.state.reactions.pending, fn p -> p.trigger != "later-loss" end)
      assert bomb != nil

      {done, _} =
        Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, bomb.id})

      assert done.phase == :won
      assert State.outcome(done.state) == :won
      assert State.actor!(done.state, "p").hp == hp
      assert State.zones!(done.state, "p").hand == ["burn"]
      assert State.zones!(done.state, "p").exhaust == ["bomb"]
      assert State.zones!(done.state, "p").powers == []
    end
  end
end
