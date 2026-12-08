defmodule Spire.OmegaTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    ActivePower,
    Actor,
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

  test "actual card plays and 48 row callback cases preserve numeric stacks and ordinary damage" do
    assert Spire.CatalogFixture.verify(Cards.Omega, "omega_card") == 16
    assert Spire.RowPowerFixture.verify(Powers.Omega.definition(), "omega_power", :turn_end) == 48
    assert Powers.fetch!("BGOmegaPower") == Powers.Omega.definition()
    for card <- Cards.Omega.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "physical copies combine and offer a fresh row choice on successive turn ends" do
    catalog = Catalog.new(Cards.definitions(), %{"base" => "BGOmega", "up" => "BGOmega+"})

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6, strength: 8, weak: 1),
        "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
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
    {ready, _} = Combat.step(one, {:play, Action.play_card("up")})
    assert State.actor!(ready.state, "p").energy == 0
    assert ready.state.powers["p"]["BGOmegaPower"].stacks == 11
    assert ActivePower.available(ready.state, "p") == []

    Enum.reduce([89, 78], ready, fn hp, current ->
      {ending, _} = Combat.step(current, :end_turn)
      [id] = Reactions.available(ending.state)
      {waiting, _} = Combat.step(ending, {:reaction, id})
      assert State.actor!(waiting.state, "e").hp == hp + 11
      {next, _} = Combat.step(waiting, {:choose_enemy, "e"})
      assert next.phase == :play
      assert State.actor!(next.state, "e").hp == hp
      assert State.actor!(next.state, "e").vulnerable == 1
      assert State.actor!(next.state, "p").weak == 1
      assert State.zones!(next.state, "p").powers == ["base", "up"]
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
      next
    end)
  end

  test "lethal end-turn damage ends combat before hand discard or enemy actions" do
    catalog = Catalog.new(Cards.definitions(), %{"omega" => "BGOmega", "held" => "BGStrike_R"})

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 3), "e" => Actor.new(:enemy, 5, 5)})
      |> State.put_zones("p", Zones.new(hand: ["omega", "held"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {ready, _} = Combat.step(combat, {:play, Action.play_card("omega")})
    {ending, _} = Combat.step(ready, :end_turn)
    [id] = Reactions.available(ending.state)
    {waiting, _} = Combat.step(ending, {:reaction, id})
    {done, _} = Combat.step(waiting, {:choose_enemy, "e"})
    assert done.phase == :won
    assert State.zones!(done.state, "p").hand == ["held"]
    assert State.zones!(done.state, "p").discard == []
    assert State.zones!(done.state, "p").powers == ["omega"]
  end
end
