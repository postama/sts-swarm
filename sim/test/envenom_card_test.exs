defmodule Spire.EnvenomCardTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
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
  alias Spire.Content.BoardGame.Cards.Envenom

  test "16 Python plays compare costs and persistent Power placement, with insufficient energy rejected" do
    assert Spire.CatalogFixture.verify(Envenom, "envenom_card") == 16
    assert Cards.fetch!("BGEnvenom") == Envenom.base()
    assert Cards.fetch!("BGEnvenom+") == Card.upgraded(Envenom.base())
    assert Envenom.upgraded().upgrade == nil

    for card <- Envenom.definitions() do
      {:literal, cost} = card.cost.expression
      catalog = Catalog.new(Envenom.definitions(), %{"copy" => card.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: cost - 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      refute Action.play_card("copy") in CardPlay.legal_actions(state, catalog, "p")

      assert_raise ArgumentError, fn ->
        CardPlay.play(state, catalog, "p", Action.play_card("copy"))
      end
    end
  end

  test "two physical Powers stack, and a two-hit card queues separate Poison after its row choice and cleanup" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "base" => "BGEnvenom",
        "up" => "BGEnvenom+",
        "spray" => "BGDaggerSpray"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100, block: 1)
      })
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "spray"]))

    state =
      Enum.reduce(["base", "up"], state, fn copy, current ->
        {next, _} = CardPlay.play(current, catalog, "p", Action.play_card(copy))
        next
      end)

    assert state.powers["p"]["BoardGame:BGEnvenomPower"].stacks == 2
    assert State.zones!(state, "p").powers == ["base", "up"]
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("spray"))
    assert waiting.poison == %{}
    assert Reactions.available(waiting) == []

    {queued, trace} =
      Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e", combat: true)

    assert Choices.preview(waiting, "e", combat: true) == %{
             observation: State.observe(queued),
             trace: trace
           }

    assert State.actor!(queued, "e").hp == 99
    assert State.zones!(queued, "p").discard == ["spray"]
    assert queued.poison == %{}
    assert length(queued.reactions.pending) == 2

    done =
      Enum.reduce(1..2, queued, fn _, current ->
        [id | _] = Reactions.available(current)
        {next, _} = Reactions.resolve(current, id)
        next
      end)

    assert done.poison == %{"e" => 4}
    assert TurnStats.get(done, "p").cards_played == 3
    assert TurnStats.get(done, "p").attacks_played == 1
  end

  test "the Power persists across turns and a blocked non-card Shiv queues Poison" do
    catalog = Catalog.new(Envenom.definitions(), %{"copy" => "BGEnvenom+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100, block: 3)
      })
      |> State.put_zones("p", Zones.new(draw: ["copy"]))
      |> Shivs.put("p", 1)

    {combat, _} =
      Combat.start(
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("copy")})
    {queued, trace} = Combat.step(combat, {:use_shiv, "e"})

    assert Combat.preview(combat, {:use_shiv, "e"}) == %{
             observation: Combat.observe(queued),
             trace: trace
           }

    assert State.actor!(queued.state, "e").hp == 100
    assert queued.state.poison == %{}
    [id] = Reactions.available(queued.state)
    {combat, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(queued)), {:reaction, id})
    assert combat.state.poison == %{"e" => 1}
    assert TurnStats.get(combat.state, "p").cards_played == 1
    assert TurnStats.get(combat.state, "p").attacks_played == 1
    {combat, _} = Combat.step(combat, :end_turn)
    [id] = Reactions.available(combat.state)
    {next, _} = Combat.step(combat, {:reaction, id})
    assert next.turn == 2
    assert State.actor!(next.state, "e").hp == 99
    assert State.zones!(next.state, "p").powers == ["copy"]
    assert next.state.powers["p"]["BoardGame:BGEnvenomPower"].stacks == 1
  end
end
