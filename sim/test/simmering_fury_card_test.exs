defmodule Spire.SimmeringFuryCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Power,
    Program,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.SimmeringFury

  test "16 Python plays compare costs, persistent placement and exact passive stacks" do
    assert Spire.CatalogFixture.verify(SimmeringFury, "simmering_fury_card") == 16

    for {card, stacks} <- [{SimmeringFury.base(), 1}, {SimmeringFury.upgraded(), 2}] do
      catalog = Catalog.new(SimmeringFury.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy")
      refute action in CardPlay.legal_actions(initial, catalog, "p")
      assert_raise ArgumentError, fn -> CardPlay.play(initial, catalog, "p", action) end
      initial = State.put_actor(initial, "p", %{State.actor!(initial, "p") | energy: 2})
      {done, _} = CardPlay.play(initial, catalog, "p", action)
      assert State.actor!(done, "p").energy == 0
      assert State.actor!(done, "p").strength == 0
      assert done.powers["p"]["BGSimmeringFuryPower"].stacks == stacks
      assert Power.hit_bonus(done, "p") == 0
      assert State.zones!(done, "p").powers == ["copy"]
      assert Reactions.available(done) == []
    end
  end

  test "entering and leaving Wrath changes every hit, with Vulnerable consumed once for the multi-hit" do
    for {card, stacks} <- [{SimmeringFury.base(), 1}, {SimmeringFury.upgraded(), 2}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "power" => card.key,
          "calm" => "BGTranquility+",
          "wrath" => "BGCrescendo",
          "first" => "BGFlyingSleeves",
          "exit" => "BGEmptyFist",
          "second" => "BGFlyingSleeves"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["power", "calm", "wrath", "first", "exit", "second"])
        )

      combat =
        Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("power")})
      {combat, _} = Combat.step(combat, {:play, Action.play_card("calm")})
      assert Power.hit_bonus(combat.state, "p") == 0
      {combat, _} = Combat.step(combat, {:play, Action.play_card("wrath")})
      assert Power.hit_bonus(combat.state, "p") == stacks
      {combat, trace} = Combat.step(combat, {:play, Action.play_card("first", "e")})
      hits = Enum.filter(trace, &(&1.op == :hit))
      assert Enum.map(hits, & &1.amount) == [2 * (2 + stacks), 2 * (2 + stacks)]
      assert Enum.map(hits, & &1.power_bonus) == [stacks, stacks]
      assert State.actor!(combat.state, "e").vulnerable == 0
      {combat, trace} = Combat.step(combat, {:play, Action.play_card("exit", "e")})
      assert Enum.find(trace, &(&1.op == :hit)).amount == 3 + stacks
      assert State.stance!(combat.state, "p") == :neutral

      {combat, trace} =
        Combat.step(
          Codec.decode_combat(Codec.encode_combat(combat)),
          {:play, Action.play_card("second", "e")}
        )

      assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [1, 1]
      assert State.actor!(combat.state, "e").hp == 100 - (5 * stacks + 13)
      assert State.actor!(combat.state, "p").strength == 0
      assert State.actor!(combat.state, "p").energy == 0
      {done, trace} = Combat.step(combat, :end_turn)
      refute Enum.any?(trace, &(&1.op == :damage and &1.target == "p"))
      assert State.actor!(done.state, "p").hp == 10
      assert State.zones!(done.state, "p").powers == ["power"]
    end
  end

  test "two physical Powers combine their passive stacks beyond the Strength cap" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGSimmeringFury",
        "upgrade" => "BGSimmeringFury+",
        "attack" => "BGFlyingSleeves"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, strength: 8),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_stance("p", :wrath)
      |> State.put_zones("p", Zones.new(hand: ["base", "upgrade", "attack"]))

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("upgrade"))
    assert state.powers["p"]["BGSimmeringFuryPower"].stacks == 3
    assert State.zones!(state, "p").powers == ["base", "upgrade"]
    {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("attack", "e"))
    assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.amount) == [13, 13]
    assert State.actor!(done, "p").strength == 8
    assert State.actor!(done, "e").hp == 74

    assert CardPlay.preview(state, catalog, "p", Action.play_card("attack", "e")) == %{
             observation: State.observe(done),
             trace: trace
           }
  end
end
