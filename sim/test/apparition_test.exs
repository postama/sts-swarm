defmodule Spire.ApparitionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "16 actual plays verify one-Energy payment, cap, Ethereal upgrade and Exhaust" do
    assert Spire.CatalogFixture.verify(Cards.Apparition, "apparition_card") == 16
    assert Powers.fetch!("BGIntangible") == Powers.InvinciblePlayer.definition()
    for card <- Cards.Apparition.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "protection survives the enemy multi-hit and expires before the next opening draw" do
    for card <- Cards.Apparition.definitions() do
      catalog = Catalog.new(Cards.Apparition.definitions(), %{"c" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      enemy =
        Program.hits(
          Target.relative(:self),
          [Target.relative(:target)],
          [Quantity.literal(:damage, 2)],
          Quantity.literal(:count, 3)
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => enemy},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {ready, _} = Combat.step(combat, {:play, Action.play_card("c")})
      assert State.actor!(ready.state, "p").hp_loss_cap_remaining == 1
      assert State.zones!(ready.state, "p").exhaust == ["c"]
      {next, _} = Combat.step(ready, :end_turn)
      assert next.phase == :play
      assert State.actor!(next.state, "p").hp == 9
      assert State.actor!(next.state, "p").hp_loss_cap_remaining == nil
      assert State.actor!(next.state, "p").hp_lost_this_turn == 0
      assert next.state.powers == %{}
      assert State.zones!(next.state, "p").exhaust == ["c"]
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
    end
  end

  test "earlier HP loss and another physical copy cannot refresh this turn's budget" do
    catalog =
      Catalog.new(Cards.Apparition.definitions(), %{"a" => "BGGhostly", "b" => "BGGhostly+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {lost, _} = Program.run(initial, Effect.lose_hp("p", Quantity.literal(:hp, 1)))
    {ready, _} = CardPlay.play(lost, catalog, "p", Action.play_card("a"))
    assert State.actor!(ready, "p").hp_loss_cap_remaining == 0
    {two, _} = CardPlay.play(ready, catalog, "p", Action.play_card("b"))
    {done, result} = Spire.Resolver.resolve(two, Effect.lose_hp("p", Quantity.literal(:hp, 5)))
    assert result.hp_lost == 0
    assert State.actor!(done, "p").hp == 9
    assert done.powers["p"]["BGIntangible"].stacks == 1
    assert State.zones!(done, "p").exhaust == ["a", "b"]
  end

  test "an unplayed base Exhausts by Ethereal and the upgrade discards, neither grants protection" do
    for card <- Cards.Apparition.definitions() do
      catalog = Catalog.new(Cards.Apparition.definitions(), %{"c" => card.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["c"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})
        |> Reactions.register(
          "enemy-boundary",
          Trigger.new(:enemy_turn_start, Program.sequence([]))
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {ending, _} = Combat.step(combat, :end_turn)

      done =
        Enum.reduce_while(1..10, ending, fn _, current ->
          if current.phase != :discard do
            {:halt, current}
          else
            [action | _] = Combat.legal_actions(current)
            {next, _} = Combat.step(current, action)
            {:cont, next}
          end
        end)

      assert done.phase != :discard
      assert State.zones!(done.state, "p").exhaust == if(card.ethereal, do: ["c"], else: [])
      assert State.zones!(done.state, "p").discard == if(card.ethereal, do: [], else: ["c"])
      assert State.actor!(done.state, "p").hp_loss_cap_remaining == nil
      assert done.state.powers == %{}
    end
  end
end
