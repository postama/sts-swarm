defmodule Spire.CombatRoundHistoryTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    CombatStats,
    Die,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  test "round count initializes explicit checkpoints and advances before draw while preserving HP history" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new())
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {state, _} = Program.run(state, Effect.lose_hp("p", Quantity.literal(:hp, 2)))

    combat =
      Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 3,
        hand_size: 1
      )

    assert CombatStats.get(combat.state, "p").hp_lost == 2
    assert Quantity.evaluate(Quantity.combat_stat("p", :rounds_started), combat.state) == 3
    {next, _} = Combat.step(combat, :end_turn)
    assert next.turn == 4
    assert CombatStats.get(next.state, "p").rounds_started == 4
    assert CombatStats.get(next.state, "p").hp_lost == 2
    assert Codec.decode_combat(Codec.encode_combat(next)) == next
    assert_raise ArgumentError, fn -> Combat.validate!(%{next | turn: 5}) end
  end

  test "only the early player boundary increments; ordinary and enemy events leave the count alone" do
    state = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})

    state =
      Enum.reduce(
        [{:turn_start_before_draw, "e"}, {:turn_start, "p"}, {:combat_start, "p"}],
        state,
        fn {event, actor}, current ->
          Reactions.record(current, Event.new(event, actor, Quantity.literal(:count, 1)))
        end
      )

    assert CombatStats.get(state, "p").rounds_started == 0

    state =
      Reactions.record(
        state,
        Event.new(:turn_start_before_draw, "p", Quantity.literal(:count, 1))
      )

    assert CombatStats.get(state, "p").rounds_started == 1
    assert CombatStats.get(Reactions.reset_turn(state), "p").rounds_started == 1
    q = Quantity.combat_stat("p", :rounds_started)
    assert q.unit == :count

    assert Codec.decode_rule(Codec.encode_rule(Effect.gain_energy("p", Quantity.as(:energy, q)))) ==
             Effect.gain_energy("p", Quantity.as(:energy, q))
  end
end
