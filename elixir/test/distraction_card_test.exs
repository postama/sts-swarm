defmodule Spire.DistractionCardTest do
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
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.Distraction

  test "16 Python plays compare costs and physical Power placement; neither version is free" do
    assert Spire.CatalogFixture.verify(Distraction, "distraction_card") == 16
    assert Cards.fetch!("BGDistraction") == Distraction.base()
    assert Cards.fetch!("BGDistraction+") == Card.upgraded(Distraction.base())
    assert Distraction.upgraded().upgrade == nil

    for card <- Distraction.definitions() do
      {:literal, cost} = card.cost.expression
      catalog = Catalog.new(Distraction.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: cost - 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      action = Action.play_card("copy")
      refute action in CardPlay.legal_actions(state, catalog, "p")
      assert_raise ArgumentError, fn -> CardPlay.play(state, catalog, "p", action) end
    end
  end

  test "Power remains in play across turns and a physical Poison card queues Block after finishing" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "power" => "BGDistraction",
        "poison" => "BGDeadlyPoison+"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["power", "poison"]))

    {combat, _} =
      Combat.start(
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 2)
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("power")})
    action = {:play, Action.play_card("poison", "e")}
    {queued, trace} = Combat.step(combat, action)
    assert Combat.preview(combat, action) == %{observation: Combat.observe(queued), trace: trace}
    assert State.actor!(queued.state, "p").block == 0
    assert State.zones!(queued.state, "p").powers == ["power"]
    assert State.zones!(queued.state, "p").discard == ["poison"]
    assert TurnStats.get(queued.state, "p").cards_played == 2
    [id] = Reactions.available(queued.state)
    {combat, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(queued)), {:reaction, id})
    assert State.actor!(combat.state, "p").block == 2
    {combat, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(combat.state)
    {combat, _} = Combat.step(combat, {:reaction, id})
    assert combat.turn == 2
    assert State.zones!(combat.state, "p").powers == ["power"]
    assert "poison" in State.zones!(combat.state, "p").hand
    {combat, _} = Combat.step(combat, action)
    [id] = Reactions.available(combat.state)
    {done, _} = Combat.step(combat, {:reaction, id})
    assert State.actor!(done.state, "p").block == 2
    assert done.state.powers["p"]["BGDistractionPower"].stacks == 2
  end
end
