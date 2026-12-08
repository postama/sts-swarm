defmodule Spire.InfiniteBladesCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Program,
    Reactions,
    Shivs,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.InfiniteBlades

  defp step(combat, action) do
    preview = Combat.preview(combat, action)
    {done, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(combat)), action)
    expected = %{observation: Combat.observe(done), trace: trace}

    expected =
      if done.state.pending_choice,
        do: Map.put(expected, :status, :requires_choice),
        else: expected

    if Map.get(preview, :status) == :requires_chance do
      assert action == :end_turn
      assert preview.blocked_effect.op == :roll_die
      assert preview.observation.state.die.face == nil
      assert preview.observation.state.shivs == combat.state.shivs
    else
      assert preview == expected
    end

    done
  end

  test "16 Python plays compare costs and Power placement without granting tokens immediately" do
    assert Spire.CatalogFixture.verify(InfiniteBlades, "infinite_blades_card") == 16
    assert Cards.fetch!("BGInfinite Blades") == InfiniteBlades.base()
    assert Cards.fetch!("BGInfinite Blades+") == Card.upgraded(InfiniteBlades.base())
    assert InfiniteBlades.upgraded().upgrade == nil

    for {card, stacks} <- [{InfiniteBlades.base(), 1}, {InfiniteBlades.upgraded(), 2}] do
      catalog = Catalog.new(InfiniteBlades.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))
        |> Shivs.put("p", 2)

      refute Action.play_card("copy") in CardPlay.legal_actions(initial, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      end

      initial = State.put_actor(initial, "p", Actor.new(:player, 10, 10, energy: 1))
      {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert done.powers["p"]["BGInfinite Blades"].stacks == stacks
      assert State.actor!(done, "p").energy == 0
      assert Shivs.count(done, "p") == 2
      assert State.zones!(done, "p").powers == ["copy"]
      assert Reactions.available(done) == []
    end
  end

  test "each variant activates on later turns and retains its physical Power through capped gains" do
    for {card, stacks} <- [{InfiniteBlades.base(), 1}, {InfiniteBlades.upgraded(), 2}] do
      catalog = Catalog.new(InfiniteBlades.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {combat, _} =
        Combat.start(
          Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
        )

      combat = step(combat, {:play, Action.play_card("copy")})
      assert Shivs.count(combat.state, "p") == 0

      Enum.reduce(1..3, combat, fn round, current ->
        waiting = step(current, :end_turn)
        [id] = Reactions.available(waiting.state)
        next = step(waiting, {:reaction, id})

        next =
          if next.state.pending_choice, do: step(next, {:choose_shiv_overflow, []}), else: next

        assert next.phase == :play
        assert next.turn == round + 1
        assert Shivs.count(next.state, "p") == min(5, stacks * round)
        assert State.zones!(next.state, "p").powers == ["copy"]
        assert next.state.powers["p"]["BGInfinite Blades"].stacks == stacks
        assert TurnStats.get(next.state, "p").cards_played == 0
        next
      end)
    end
  end

  test "base and upgraded physical copies combine; Accuracy applies to next-turn overflow attacks" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGInfinite Blades",
        "up" => "BGInfinite Blades+",
        "accuracy" => "BGAccuracy+"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "accuracy"]))

    {combat, _} =
      Combat.start(
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
      )

    combat = step(combat, {:play, Action.play_card("base")})
    combat = step(combat, {:play, Action.play_card("up")})
    combat = step(combat, {:play, Action.play_card("accuracy")})
    assert combat.state.powers["p"]["BGInfinite Blades"].stacks == 3
    assert Shivs.count(combat.state, "p") == 0
    combat = %{combat | state: Shivs.put(combat.state, "p", 4)}
    combat = step(combat, :end_turn)
    [id] = Reactions.available(combat.state)
    combat = step(combat, {:reaction, id})
    combat = step(combat, {:choose_shiv_overflow, ["e"]})
    combat = step(combat, {:choose_shiv_overflow, ["e"]})
    assert State.actor!(combat.state, "e").hp == 96
    assert Shivs.count(combat.state, "p") == 5
    done = step(combat, {:use_shiv, "e"})
    assert State.actor!(done.state, "e").hp == 94
    assert Shivs.count(done.state, "p") == 4
    assert TurnStats.get(done.state, "p").attacks_played == 3
    assert TurnStats.get(done.state, "p").cards_played == 0
    assert State.zones!(done.state, "p").powers == ["base", "up", "accuracy"]
  end
end
