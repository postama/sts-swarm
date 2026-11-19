defmodule Spire.BlockTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Quantity, Resolver, State}

  test "player Block caps at 20 and reports only the actual gain" do
    for block <- 0..20, amount <- [0, 1, 3, 20, 100] do
      state = State.new(%{"player" => Actor.new(:player, 5, 10, block: block)})
      effect = Effect.gain_block("player", Quantity.literal(:block, amount))
      {next, consequence} = Resolver.resolve(state, effect)
      assert State.actor!(next, "player").block == min(20, block + amount)
      assert consequence.block_gained == min(20 - block, amount)
      assert Resolver.preview(state, effect) == consequence
    end
  end

  test "enemy Block has no player-board cap" do
    state = State.new(%{"enemy" => Actor.new(:enemy, 5, 10, block: 19)})
    effect = Effect.gain_block("enemy", Quantity.literal(:block, 5))
    {next, consequence} = Resolver.resolve(state, effect)
    assert State.actor!(next, "enemy").block == 24
    assert consequence.block_gained == 5
  end

  test "doubling Block composes a resource read with an ordinary Block gain" do
    state = State.new(%{"player" => Actor.new(:player, 5, 10, block: 7)})
    effect = Effect.gain_block("player", Quantity.resource("player", :block))
    {next, _} = Resolver.resolve(state, effect)
    assert State.actor!(next, "player").block == 14
    {next, _} = Resolver.resolve(next, effect)
    assert State.actor!(next, "player").block == 20
    assert State.actor!(state, "player").block == 7
  end
end
