defmodule Spire.ToolsOfTheTradeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card and 216 pair sequences cover stacked choices and discard callbacks" do
    assert Spire.CatalogFixture.verify(Cards.ToolsOfTheTrade, "tools_of_the_trade_card") == 16

    assert Spire.DrawDiscardPairFixture.verify(
             Powers.ToolsOfTheTrade.definition(),
             "tools_of_the_trade_pairs"
           ) == 216

    assert Powers.fetch!("ToolsOfTheTrade") == Powers.ToolsOfTheTrade.definition()
    for card <- Cards.ToolsOfTheTrade.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "normal opening draw precedes two physical copies and Reflex resolves before the second pair" do
    draw = ["last", "c", "b", "a", "first", "opening"]

    copies =
      Map.new(draw, &{&1, "BGStrike_R"})
      |> Map.merge(%{
        "base" => "BGToolsOfTheTrade",
        "up" => "BGToolsOfTheTrade+",
        "reflex" => "BGReflex"
      })

    catalog = Catalog.new(Cards.definitions(), copies)

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["base", "up", "reflex"],
          retain_grants: ["reflex"],
          draw: draw,
          known_top: Enum.reverse(draw)
        )
      )
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.AfterImage.definition(),
          Quantity.literal(:count, 1)
        )
      )

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {one, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {ready, _} = Combat.step(one, {:play, Action.play_card("up")})
    assert State.actor!(ready.state, "p").energy == 0
    assert ready.state.powers["p"]["ToolsOfTheTrade"].stacks == 2
    assert State.zones!(ready.state, "p").hand == ["reflex"]
    {start, _} = Combat.step(ready, :end_turn)
    assert State.zones!(start.state, "p").hand == ["reflex", "opening"]
    [id] = Reactions.available(start.state)
    {first, _} = Combat.step(start, {:reaction, id})
    assert State.zones!(first.state, "p").hand == ["reflex", "opening", "first"]
    {callbacks, _} = Combat.step(first, {:choose_cards, ["reflex"]})
    assert State.zones!(callbacks.state, "p").hand == ["opening", "first"]
    assert length(callbacks.state.reaction_continuations) == 1
    assert Codec.decode_combat(Codec.encode_combat(callbacks)) == callbacks
    second = drain(callbacks)
    assert State.zones!(second.state, "p").hand == ["opening", "first", "a", "b", "c"]
    assert State.zones!(second.state, "p").draw == ["last"]
    assert State.actor!(second.state, "p").block == 1
    {callbacks, _} = Combat.step(second, {:choose_cards, ["opening"]})
    done = drain(callbacks)
    assert done.phase == :play
    assert State.actor!(done.state, "p").block == 2
    assert State.actor!(done.state, "p").energy == 3
    assert State.zones!(done.state, "p").hand == ["first", "a", "b", "c"]
    assert State.zones!(done.state, "p").powers == ["base", "up"]
    assert State.zones!(done.state, "p").retained == []
    assert done.state.reaction_continuations == []
  end

  defp drain(combat) do
    case Reactions.available(combat.state) do
      [] ->
        combat

      [id | _] ->
        {next, _} = Combat.step(combat, {:reaction, id})
        drain(next)
    end
  end

  test "upgraded zero cost preserves the same ability while the base requires one Energy" do
    for card <- Cards.ToolsOfTheTrade.definitions() do
      catalog = Catalog.new(Cards.ToolsOfTheTrade.definitions(), %{"c" => card.key})

      initial =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      assert Action.play_card("c") in CardPlay.legal_actions(initial, catalog, "p") ==
               (card == Cards.ToolsOfTheTrade.upgraded())
    end
  end
end
