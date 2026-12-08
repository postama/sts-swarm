defmodule Spire.DamageTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Quantity, Resolver, State}
  @fixtures __DIR__ |> Path.join("fixtures/damage.json") |> File.read!() |> :json.decode()

  test "resource transitions match Python's real card-play path" do
    for example <- @fixtures["cases"] do
      state = state(example["hp"], example["block"])
      effect = Effect.damage("target", Quantity.literal(:damage, example["damage"]))
      {next, _} = Resolver.resolve(state, effect)
      actor = State.actor!(next, "target")
      assert actor.hp == example["after_hp"]
      assert actor.block == example["after_block"]
    end
  end

  defp state(hp, block, role \\ :enemy) do
    State.new(%{"target" => Actor.new(role, hp, 10, block: block)})
  end

  test "damage consumes Block before HP and reports exact bounded loss for either side" do
    for role <- [:player, :enemy], hp <- 0..10, block <- 0..10, damage <- 0..15 do
      state = state(hp, block, role)
      effect = Effect.damage("target", Quantity.literal(:damage, damage))
      {next, consequence} = Resolver.resolve(state, effect)
      actor = State.actor!(next, "target")
      assert actor.block == max(0, block - damage)
      assert actor.hp == max(0, hp - max(0, damage - block))
      assert consequence.block_consumed == block - actor.block
      assert consequence.hp_lost == hp - actor.hp
      assert consequence.defeated == (hp > 0 and actor.hp == 0)
      assert consequence == Resolver.preview(state, effect)
      assert State.actor!(state, "target").hp == hp
      assert State.actor!(state, "target").block == block
    end
  end

  test "three damage against two Block loses one HP, with numeric consequence features" do
    effect = Effect.damage("target", Quantity.literal(:damage, 3))
    {next, result} = Resolver.resolve(state(10, 2), effect)
    assert %{block_consumed: 2, hp_lost: 1, defeated: false} = result
    assert State.actor!(next, "target").hp == 9
    assert Effect.mechanics(effect).amount == %{op: :literal, unit: :damage, value: 3}
  end

  test "Block-scaled damage composes the ordinary operation with a typed resource read" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 10, 10, block: 5),
        "target" => Actor.new(:enemy, 10, 10, block: 2)
      })

    amount = Quantity.as(:damage, Quantity.resource("player", :block))
    effect = Effect.damage("target", amount)
    {next, result} = Resolver.resolve(state, effect)
    assert result.hp_lost == 3
    assert State.actor!(next, "player").block == 5
    assert Effect.mechanics(effect).amount.input.resource == :block
  end

  test "observation and preview exclude RNG and unrelated simulator state" do
    state = state(10, 2)
    other = %{state | rng: Spire.RNG.new(900)}
    effect = Effect.damage("target", Quantity.literal(:damage, 3))
    assert State.observe(state) == State.observe(other)
    refute Map.has_key?(State.observe(state), :rng)
    assert Resolver.preview(state, effect) == Resolver.preview(other, effect)
  end

  test "resource invariants and incompatible units are rejected" do
    assert_raise ArgumentError, fn -> Actor.new(:player, 10, 10, block: 21) end
    assert_raise ArgumentError, fn -> Actor.new(:enemy, -1, 10) end
    assert_raise FunctionClauseError, fn -> Quantity.literal(:damage, -1) end
    assert_raise FunctionClauseError, fn -> Effect.damage("target", Quantity.literal(:hp, 3)) end

    assert_raise FunctionClauseError, fn ->
      Quantity.add(Quantity.literal(:hp, 1), Quantity.literal(:block, 2))
    end
  end
end
