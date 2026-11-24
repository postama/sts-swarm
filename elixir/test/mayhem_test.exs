defmodule Spire.MayhemTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    ActivePower,
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual card plays and 576 source activations verify costs, stacked sequential plays and one use" do
    assert Spire.CatalogFixture.verify(Cards.Mayhem, "mayhem_card") == 16
    assert Spire.QueuedPlayFixture.verify("mayhem_power", nil, Powers.Mayhem.definition()) == 576
    assert Powers.fetch!("BGMayhemPower") == Powers.Mayhem.definition()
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

  test "Combat preview stops before an unknown Mayhem draw" do
    {state, catalog} = build(1, ["first"])
    state = State.put_zones(state, "p", Zones.new(draw: ["first"]))

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    assert Combat.preview(combat, {:activate_power, "BGMayhemPower"}).status == :requires_chance
    assert State.actor!(combat.state, "e").hp == 100
    assert combat.state.rng == state.rng
  end

  test "card-triggered reactions finish between stacked draws and serialize the remaining activation" do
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

    {waiting, _} = ActivePower.activate(state, "p", "BGMayhemPower", catalog: catalog)
    assert State.actor!(waiting, "e").hp == 99
    assert State.zones!(waiting, "p").draw == ["second"]
    assert State.zones!(waiting, "p").discard == ["first"]
    assert waiting.reaction_continuations != []
    assert ActivePower.remaining(waiting, "p", "BGMayhemPower") == 0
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
    assert ActivePower.available(done, "p") == []
    assert TurnStats.get(done, "p").cards_played == 2
  end

  test "physical copies stack, unused end-turn activation shares the manual budget, and a new turn renews it" do
    {state, catalog} = build(0, ["second", "first"], ["base", "up"])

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
    {waiting, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(waiting)
    {ready, _} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})
    assert ready.turn == 2
    assert State.actor!(ready.state, "e").hp == 98
    assert ActivePower.remaining(ready.state, "p", "BGMayhemPower") == 1
    {used, _} = Combat.step(ready, {:activate_power, "BGMayhemPower"})
    assert ActivePower.remaining(used.state, "p", "BGMayhemPower") == 0
    {ending, _} = Combat.step(used, :end_turn)
    assert ending.state.reactions.pending == []
    [{:discard, _} = discard] = Combat.legal_actions(ending)
    {ended, _} = Combat.step(ending, discard)
    assert ended.turn == 3
    assert ended.state.reactions.pending == []
  end
end
