defmodule Spire.MayhemTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    Event,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card plays verify costs, registration, and start-of-turn Power trigger" do
    assert Spire.CatalogFixture.verify(Cards.Mayhem, "mayhem_card") == 16
    assert Powers.fetch!("BGMayhemPower") == Powers.Mayhem.definition()
    assert [trigger] = Powers.Mayhem.definition().triggers
    assert trigger.event == :turn_start
    assert Powers.Mayhem.definition().active == nil
    for card <- Cards.Mayhem.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  defp build(stacks, draw, hand \\ []) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "first" => "BGStrike_R",
        "second" => "BGStrike_R",
        "base" => "BGMayhem",
        "up" => "BGMayhem+"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: hand, draw: draw, known_top: Enum.reverse(draw)))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    state =
      if stacks > 0,
        do:
          elem(
            PowerChange.resolve(
              state,
              PowerChange.new(
                :apply_power,
                "p",
                Powers.Mayhem.definition(),
                Quantity.literal(:count, stacks)
              )
            ),
            0
          ),
        else: state

    {state, catalog}
  end

  test "Combat preview stops before an unknown start-of-turn Mayhem draw" do
    {state, catalog} = build(1, ["first"])
    state = State.put_zones(state, "p", Zones.new(draw: ["first"]))
    queued = Reactions.record(state, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(queued)

    combat =
      Combat.new(queued, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 2
      )

    assert Combat.preview(combat, {:reaction, id}).status == :requires_chance
    assert State.actor!(combat.state, "e").hp == 100
    assert combat.state.rng == state.rng
  end

  test "card-triggered reactions finish between stacked start-of-turn draws and serialize continuation" do
    {state, catalog} = build(2, ["second", "first"])

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Envenom.definition(),
          Quantity.literal(:count, 1)
        )
      )

    queued = Reactions.record(state, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))
    [mayhem_id] = Reactions.available(queued)
    {waiting, _} = Reactions.resolve(queued, mayhem_id, catalog: catalog)
    assert State.actor!(waiting, "e").hp == 99
    assert State.zones!(waiting, "p").draw == ["second"]
    assert State.zones!(waiting, "p").discard == ["first"]
    assert waiting.reaction_continuations != []
    [id] = Reactions.available(waiting)

    {next, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id, catalog: catalog)

    assert Spire.Poison.count(next, "e") == 1
    assert State.actor!(next, "e").hp == 98
    assert State.zones!(next, "p").discard == ["first", "second"]
    [id] = Reactions.available(next)

    {done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(next)), id, catalog: catalog)

    assert Spire.Poison.count(done, "e") == 2
    assert done.reaction_continuations == []
    assert TurnStats.get(done, "p").cards_played == 2
  end

  test "physical copies stack and trigger at the start of the next turn rather than the turn played" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "open" => "BGDefend_R",
        "first" => "BGStrike_R",
        "second" => "BGStrike_R",
        "base" => "BGMayhem",
        "up" => "BGMayhem+"
      })

    draw = ["second", "first", "open"]

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(hand: ["base", "up"], draw: draw, known_top: Enum.reverse(draw))
      )
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("base")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("up")})
    assert combat.state.powers["p"]["BGMayhemPower"].stacks == 2
    assert State.zones!(combat.state, "p").powers == ["base", "up"]

    # Ending turn 1 does NOT trigger Mayhem on turn 1; it advances to turn 2 and queues :turn_start
    {waiting, _} = Combat.step(combat, :end_turn)
    assert waiting.turn == 2
    assert State.actor!(waiting.state, "e").hp == 100
    [{:reaction, id}] = Combat.legal_actions(waiting)
    {ready, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})
    assert ready.turn == 2
    assert State.actor!(ready.state, "e").hp == 98
    assert State.zones!(ready.state, "p").discard == ["first", "second"]
  end
end
