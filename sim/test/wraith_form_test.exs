defmodule Spire.WraithFormTest do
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
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual Python plays and repeated renewal/expiry callbacks" do
    assert Spire.TimedCardFixture.verify(Cards.WraithForm, "wraith_form") == 12
    assert Powers.fetch!("BGWraithFormPower") == Powers.WraithForm.definition()
    for card <- Cards.WraithForm.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "protection renews after opening draw and stops on the final round" do
    for {key, rounds} <- [{"BGWraithForm", 2}, {"BGWraithForm+", 3}] do
      catalog = Catalog.new(Cards.WraithForm.definitions(), %{"c" => key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))
        |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

      enemy =
        Program.hits(
          Spire.Target.relative(:self),
          [Spire.Target.relative(:target)],
          [Quantity.literal(:damage, 4)],
          Quantity.literal(:count, 2)
        )

      combat =
        Combat.new(state, catalog, "p", ["e"], %{"e" => enemy},
          phase: :play,
          turn: 1,
          hand_size: 1
        )

      {combat, _} = Combat.step(combat, {:play, Action.play_card("c")})
      assert State.actor!(combat.state, "p").hp_loss_cap_remaining == 1

      done =
        Enum.reduce(1..rounds, combat, fn tick, current ->
          {waiting, _} = Combat.step(current, :end_turn)
          assert State.actor!(waiting.state, "p").hp == 10 - tick
          assert State.actor!(waiting.state, "p").hp_loss_cap_remaining == nil
          assert waiting.state.die.locked
          [id] = Reactions.available(waiting.state)

          {ready, _} =
            Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

          assert State.actor!(ready.state, "p").hp_loss_cap_remaining ==
                   if(tick < rounds, do: 1, else: nil)

          assert State.zones!(ready.state, "p").exhaust == if(tick < rounds, do: [], else: ["c"])
          ready
        end)

      assert done.state.reactions.one_shots == []
    end
  end

  test "two physical copies share the cap without refreshing HP-loss allowance" do
    catalog =
      Catalog.new(Cards.WraithForm.definitions(), %{"a" => "BGWraithForm", "b" => "BGWraithForm+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("a"))
    {state, _} = Program.run(state, Effect.lose_hp("p", Quantity.literal(:hp, 4)))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("b"))
    assert State.actor!(state, "p").hp == 9
    assert State.actor!(state, "p").hp_loss_cap_remaining == 0
    assert length(state.reactions.one_shots) == 2
    assert State.zones!(state, "p").powers == ["a", "b"]
  end
end
