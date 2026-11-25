defmodule Spire.EnemyPowersTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Event, PowerChange, Program, Quantity, Reactions, State}
  alias Spire.Content.BoardGame.Powers.{Enraged, Flight, OrbWalker, SporeCloud}

  test "Enraged reacts to the player who played a Skill and deals blockable non-hit damage" do
    state =
      State.new(%{
        "e" => Actor.new(:enemy, 5, 5),
        "p1" => Actor.new(:player, 10, 10),
        "p2" => Actor.new(:player, 10, 10, block: 1)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", Enraged.definition(), count(2))
      )

    state = Reactions.record(state, Event.new(:attack_played, "p1", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:skill_played, "p2", count(1)))
    state = state |> Codec.encode_state() |> Codec.decode_state()
    [reaction] = Reactions.available(state)

    assert {next, [%{op: :reaction_resolved}, %{op: :damage}]} =
             Reactions.resolve(state, reaction)

    assert State.actor!(next, "p1").hp == 10
    assert %{hp: 9, block: 0} = State.actor!(next, "p2")
  end

  test "Orb Walker Strength resolves only at the owning enemy's turn end" do
    state = State.new(%{"e1" => Actor.new(:enemy, 5, 5), "e2" => Actor.new(:enemy, 5, 5)})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e1", OrbWalker.definition(), count(1))
      )

    state = Reactions.record(state, Event.new(:enemy_turn_end, "e2", count(1)))
    state = Reactions.record(state, Event.new(:enemy_turn_start, "e1", count(1)))
    assert Reactions.available(state) == []
    state = Reactions.record(state, Event.new(:enemy_turn_end, "e1", count(1)))
    [reaction] = Reactions.available(state)
    {next, _} = Reactions.resolve(state, reaction)
    assert State.actor!(next, "e1").strength == 1
    assert State.actor!(next, "e2").strength == 0
  end

  test "Flying limits each modified hit before Block and leaves direct damage alone" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, strength: 2),
        "e" => Actor.new(:enemy, 10, 10, block: 1, vulnerable: 1)
      })

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(:apply_power, "e", Flight.definition(), count(1))
      )

    state = state |> Codec.encode_state() |> Codec.decode_state()
    damage = Quantity.literal(:damage, 3)
    {next, trace} = Program.run(state, Program.hits("p", ["e"], [damage, damage]))
    assert for(%{op: :hit, amount: amount} <- trace, do: amount) == [1, 1]
    assert %{hp: 9, block: 0, vulnerable: 0} = State.actor!(next, "e")
    {next, _} = Program.run(next, Effect.damage("e", damage))
    assert State.actor!(next, "e").hp == 6
  end

  test "Spore Cloud affects the solo player after its owner's defeat only during ongoing combat" do
    for remaining <- [0, 1] do
      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "cloud" => Actor.new(:enemy, 1, 1),
          "other" => Actor.new(:enemy, remaining, 1)
        })

      {state, _} =
        PowerChange.resolve(
          state,
          PowerChange.new(:apply_power, "cloud", SporeCloud.definition(), count(1))
        )

      state = state |> Codec.encode_state() |> Codec.decode_state()
      {state, _} = Program.run(state, Effect.damage("cloud", Quantity.literal(:damage, 1)))

      case Reactions.available(state) do
        [] ->
          assert remaining == 0

        [reaction] ->
          assert remaining == 1
          {next, _} = Reactions.resolve(state, reaction)
          assert State.actor!(next, "p").vulnerable == 1
      end
    end
  end

  defp count(n), do: Quantity.literal(:count, n)
end
