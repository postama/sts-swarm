defmodule Spire.HPLossTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Quantity, Resolver, State}

  test "direct HP loss bypasses Block and cannot lose more HP than remains" do
    for role <- [:player, :enemy], hp <- 0..10, block <- [0, 2, 20], amount <- [0, 1, 3, 15] do
      state = State.new(%{"target" => Actor.new(role, hp, 10, block: block)})
      effect = Effect.lose_hp("target", Quantity.literal(:hp, amount))
      {next, consequence} = Resolver.resolve(state, effect)
      assert State.actor!(next, "target").hp == max(0, hp - amount)
      enemy_defeated = role == :enemy and hp > 0 and amount >= hp
      assert State.actor!(next, "target").block == if(enemy_defeated, do: 0, else: block)
      assert consequence.tokens_cleared.block == if(enemy_defeated, do: block, else: 0)
      assert consequence.hp_lost == min(hp, amount)
      assert consequence.block_consumed == 0
      assert consequence.defeated == (hp > 0 and amount >= hp)
      assert consequence == Resolver.preview(state, effect)
    end
  end

  test "damage and direct loss remain distinct in representation and behavior" do
    state = State.new(%{"target" => Actor.new(:player, 5, 10, block: 3)})
    loss = Effect.lose_hp("target", Quantity.literal(:hp, 3))
    damage = Effect.damage("target", Quantity.literal(:damage, 3))
    refute Effect.mechanics(loss) == Effect.mechanics(damage)
    assert Resolver.preview(state, loss).hp_lost == 3
    assert Resolver.preview(state, damage).hp_lost == 0
  end
end
