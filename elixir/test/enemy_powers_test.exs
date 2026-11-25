defmodule Spire.EnemyPowersTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Event, PowerChange, Quantity, Reactions, State}
  alias Spire.Content.BoardGame.Powers.{Enraged, OrbWalker}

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

  defp count(n), do: Quantity.literal(:count, n)
end
