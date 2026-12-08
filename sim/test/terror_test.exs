defmodule Spire.TerrorTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Terror

  test "64 actual Python plays verify capped Vulnerable, payment and upgrade-dependent cleanup" do
    assert Spire.CatalogFixture.verify(Terror, "terror") == 64
  end

  test "Exhaust triggers depend on the upgrade and later hits share Weak/Vulnerable cancellation" do
    for {card, exhausts} <- [{Terror.base(), true}, {Terror.upgraded(), false}], weak <- [0, 1] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "feel" => "BGFeel No Pain",
          "terror" => card.key,
          "first" => "BGTwin Strike",
          "second" => "BGTwin Strike"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 4, strength: 2, weak: weak),
          "e" => Actor.new(:enemy, 40, 40, block: 2, weak: 2)
        })
        |> State.put_zones("p", Zones.new(hand: ["feel", "terror", "first", "second"]))

      {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("feel"))
      {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("terror", "e"))
      assert State.actor!(queued, "e").vulnerable == 1
      assert State.actor!(queued, "e").weak == 2
      assert State.actor!(queued, "p").weak == weak
      assert State.actor!(queued, "p").block == 0

      assert CardPlay.preview(state, catalog, "p", Action.play_card("terror", "e")) == %{
               observation: State.observe(queued),
               trace: trace
             }

      ready =
        if exhausts do
          [id] = Reactions.available(queued)
          {next, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
          next
        else
          assert Reactions.available(queued) == []
          queued
        end

      assert State.actor!(ready, "p").block == if(exhausts, do: 1, else: 0)
      {first, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("first", "e"))
      damage = if weak == 1, do: 3, else: 6
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [damage, damage]
      assert State.actor!(first, "p").weak == 0
      assert State.actor!(first, "e").vulnerable == 0
      {done, trace} = CardPlay.play(first, catalog, "p", Action.play_card("second", "e"))
      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [3, 3]
      assert State.actor!(done, "e").hp == 36 - 2 * damage
      assert State.actor!(done, "e").weak == 2
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").exhaust == if(exhausts, do: ["terror"], else: [])

      assert State.zones!(done, "p").discard ==
               if(exhausts, do: ["first", "second"], else: ["terror", "first", "second"])
    end
  end

  test "a capped target is still legal, but neither version can target a defeated enemy or play for free" do
    for card <- Terror.definitions() do
      catalog = Catalog.new(Terror.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 20, 20, vulnerable: 3),
          "dead" => Actor.new(:enemy, 0, 20)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy", "dead") in CardPlay.legal_actions(state, catalog, "p")
      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      debuff = Enum.find(trace, &(&1.op == :apply_vulnerable))
      assert debuff.change == 0
      assert State.actor!(done, "p").energy == 0
      poor = State.put_actor(state, "p", %{State.actor!(state, "p") | energy: 0})
      refute Action.play_card("copy", "e") in CardPlay.legal_actions(poor, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(poor, catalog, "p", Action.play_card("copy", "e"))
      end
    end
  end
end
