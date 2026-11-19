defmodule Spire.HealTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Quantity, Resolver, State}

  test "healing caps at maximum HP and exposes actual recovery" do
    for role <- [:player, :enemy], hp <- 1..10, amount <- [0, 1, 5, 100] do
      state = State.new(%{"target" => Actor.new(role, hp, 10, block: 2)})
      effect = Effect.heal("target", Quantity.literal(:hp, amount))
      {next, result} = Resolver.resolve(state, effect)
      assert State.actor!(next, "target").hp == min(10, hp + amount)
      assert result.hp_gained == min(10 - hp, amount)
      assert State.actor!(next, "target").block == 2
      assert result == Resolver.preview(state, effect)
    end
  end

  test "healing amount can read and scale a resource without a new effect type" do
    state = State.new(%{"target" => Actor.new(:player, 1, 10, block: 3)})

    amount =
      Quantity.resource("target", :block) |> Quantity.scale(2) |> then(&Quantity.as(:hp, &1))

    effect = Effect.heal("target", amount)
    {next, _} = Resolver.resolve(state, effect)
    assert State.actor!(next, "target").hp == 7
    assert Effect.mechanics(effect).amount.input.factor == 2
  end
end
