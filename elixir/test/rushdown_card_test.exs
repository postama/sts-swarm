defmodule Spire.RushdownCardTest do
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
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Rushdown

  test "16 Python plays compare payment, persistent Power placement and absence of immediate draws" do
    assert Spire.CatalogFixture.verify(Rushdown, "rushdown_card") == 16

    for {card, stacks} <- [{Rushdown.base(), 2}, {Rushdown.upgraded(), 3}] do
      catalog = Catalog.new(Rushdown.definitions(), %{"copy" => card.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 40, 40)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      {done, _} = CardPlay.play(initial, catalog, "p", Action.play_card("copy"))
      assert done.powers["p"]["BGRushdownPower"].stacks == stacks
      assert State.actor!(done, "p").energy == 0
      assert Reactions.available(done) == []
      assert State.zones!(done, "p").powers == ["copy"]
    end
  end

  test "base and upgraded physical Powers combine into one five-card trigger that resets next turn" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    copies =
      %{
        "base" => "BGRushdown",
        "upgrade" => "BGRushdown+",
        "first" => "BGCrescendo",
        "second" => "BGCrescendo",
        "calm" => "BGTranquility+"
      }
      |> Map.merge(Map.new(["a", "b", "c", "d", "e", "f"], &{&1, "idle"}))

    catalog = Catalog.new(Cards.definitions() ++ [idle], copies)

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)})
      |> State.put_zones("p", Zones.new(hand: ["base", "upgrade", "first", "second", "calm"]))

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)

    {combat, _} = Combat.start(combat)
    zones = State.zones!(combat.state, "p")

    combat = %{
      combat
      | state:
          State.put_zones(combat.state, "p", %{
            zones
            | draw: ["a", "b", "c", "d", "e", "f"],
              known_top: ["f", "e", "d", "c", "b", "a"]
          })
    }

    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("upgrade")})
    assert combat.state.powers["p"]["BGRushdownPower"].stacks == 5
    assert State.zones!(combat.state, "p").powers == ["base", "upgrade"]
    {waiting, _} = Combat.step(combat, {:play, Action.play_card("first")})
    [id] = Reactions.available(waiting.state)

    {ready, trace} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})

    assert Combat.preview(waiting, {:reaction, id}) == %{
             observation: Combat.observe(ready),
             trace: trace
           }

    assert State.zones!(ready.state, "p").hand == ["second", "calm", "f", "e", "d", "c", "b"]
    {ending, _} = Spire.CombatTestHelper.end_turn_and_resolve(ready)
    next = discard(ending)
    assert next.phase == :play
    assert State.actor!(next.state, "p").hp == 9
    assert State.zones!(next.state, "p").hand == ["second", "calm", "a"]
    {calm, _} = Combat.step(next, {:play, Action.play_card("calm")})
    {waiting, _} = Combat.step(calm, {:play, Action.play_card("second")})
    [id] = Reactions.available(waiting.state)
    assert Combat.preview(waiting, {:reaction, id}).status == :requires_chance
    {done, _} = Combat.step(waiting, {:reaction, id})
    assert Enum.sort(State.zones!(done.state, "p").hand) == ["a", "b", "c", "d", "e", "f"]
    assert State.zones!(done.state, "p").powers == ["base", "upgrade"]
    assert done.state.powers["p"]["BGRushdownPower"].stacks == 5
    assert Reactions.available(done.state) == []
  end

  defp discard(combat) do
    case Enum.find(Combat.legal_actions(combat), &match?({:discard, _}, &1)) do
      nil ->
        combat

      action ->
        {next, _} = Combat.step(combat, action)
        discard(next)
    end
  end
end
