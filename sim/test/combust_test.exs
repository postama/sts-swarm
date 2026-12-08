defmodule Spire.CombustTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    ActivePower,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    Program,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual Python fixtures cover physical cards and 96 manual/fallback target decisions" do
    assert Spire.CatalogFixture.verify(Cards.Combust, "combust_card") == 16
    assert Spire.ActivePowerFixture.verify(Powers.Combust.definition(), "combust") == 96
    assert Powers.fetch!("BGCombust") == Powers.Combust.definition()
    for card <- Cards.Combust.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "new physical copies add damage without refreshing a spent activation" do
    catalog = Catalog.new(Cards.definitions(), %{"base" => "BGCombust", "up" => "BGCombust+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {one, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {waiting, _} = Combat.step(one, {:activate_power, "BGCombust"})
    assert ActivePower.remaining(waiting.state, "p", "BGCombust") == 0
    {used, _} = Combat.step(waiting, {:choose_enemy, "e"})
    assert State.actor!(used.state, "e").hp == 99
    {more, _} = Combat.step(used, {:play, Action.play_card("up")})
    assert more.state.powers["p"]["BGCombust"].stacks == 3
    refute {:activate_power, "BGCombust"} in Combat.legal_actions(more)
    assert State.zones!(more.state, "p").powers == ["base", "up"]
    {next_turn, _} = Combat.step(more, :end_turn)
    assert next_turn.phase == :play
    assert State.actor!(next_turn.state, "e").hp == 99
    assert {:activate_power, "BGCombust"} in Combat.legal_actions(next_turn)
    {ending, _} = Combat.step(next_turn, :end_turn)
    [id] = Reactions.available(ending.state)
    {row_choice, _} = Combat.step(ending, {:reaction, id})
    {done, _} = Combat.step(row_choice, {:choose_enemy, "e"})
    assert done.phase == :play
    assert State.actor!(done.state, "e").hp == 96
    assert State.actor!(done.state, "p").hp == 10
    assert State.zones!(done.state, "p").powers == ["base", "up"]
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end

  test "card cannot be played without paying one Energy" do
    for card <- Cards.Combust.definitions() do
      catalog = Catalog.new(Cards.Combust.definitions(), %{"c" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      refute Action.play_card("c") in CardPlay.legal_actions(initial, catalog, "p")
    end
  end
end
