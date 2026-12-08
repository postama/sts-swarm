defmodule Spire.StatusTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Quantity, Reactions, Resolver, State, Trigger}
  @fixtures __DIR__ |> Path.join("fixtures/status.json") |> File.read!() |> :json.decode()

  test "ordinary bounded status gains and Strength losses agree with Python" do
    for example <- @fixtures["cases"] do
      role = if example["role"] == "player", do: :player, else: :enemy

      unit =
        %{"strength" => :strength, "weak" => :weak, "vulnerable" => :vulnerable}[
          example["resource"]
        ]

      actor = Actor.new(role, 5, 10, [{unit, example["initial"]}])
      state = State.new(%{"target" => actor})
      quantity = Quantity.literal(unit, example["amount"])

      effect =
        case example["op"] do
          "gain_strength" -> Effect.gain_strength("target", quantity)
          "lose_strength" -> Effect.lose_strength("target", quantity)
          "apply_weak" -> Effect.apply_weak("target", quantity)
          "apply_vulnerable" -> Effect.apply_vulnerable("target", quantity)
        end

      {next, result} = Resolver.resolve(state, effect)
      assert Map.fetch!(State.actor!(next, "target"), unit) == example["after"]
      assert result.change == example["after"] - example["initial"]
      assert Resolver.preview(state, effect) == result
      assert Codec.decode_state(Codec.encode_state(next)) == next
      assert Codec.decode_rule(Codec.encode_rule(effect)) == effect
    end
  end

  test "partial reduction floors at zero and clearing composes a resource read" do
    for count <- 0..3, amount <- 0..5, unit <- [:weak, :vulnerable] do
      state = State.new(%{"player" => Actor.new(:player, 5, 10, [{unit, count}])})
      build = if unit == :weak, do: &Effect.remove_weak/2, else: &Effect.remove_vulnerable/2
      {next, result} = Resolver.resolve(state, build.("player", Quantity.literal(unit, amount)))
      assert Map.fetch!(State.actor!(next, "player"), unit) == max(0, count - amount)
      assert result.change == -min(count, amount)
      {cleared, _} = Resolver.resolve(state, build.("player", Quantity.resource("player", unit)))
      assert Map.fetch!(State.actor!(cleared, "player"), unit) == 0
    end
  end

  test "ordinary Strength removal is bounded and can implement later temporary cleanup" do
    for strength <- 0..8, amount <- [0, 1, 3, 20] do
      state = State.new(%{"player" => Actor.new(:player, 5, 10, strength: strength)})

      {next, result} =
        Resolver.resolve(
          state,
          Effect.lose_strength("player", Quantity.literal(:strength, amount))
        )

      assert State.actor!(next, "player").strength == max(0, strength - amount)
      assert result.change == -min(strength, amount)
    end
  end

  test "debuff reactions receive actual tokens applied and zero gains emit nothing" do
    trigger =
      Trigger.new(
        :debuff_applied,
        Effect.gain_block("player", Quantity.as(:block, Quantity.event_amount(:count)))
      )

    state =
      State.new(%{
        "player" => Actor.new(:player, 5, 10),
        "enemy" => Actor.new(:enemy, 10, 10, weak: 2)
      })
      |> Reactions.register("debuff-reward", trigger)

    {next, _} = Resolver.resolve(state, Effect.apply_weak("enemy", Quantity.literal(:weak, 10)))
    assert length(next.reactions.pending) == 1
    [id] = Reactions.available(next)
    {next, _} = Reactions.resolve(next, id)
    assert State.actor!(next, "player").block == 1
    {next, _} = Resolver.resolve(next, Effect.apply_weak("enemy", Quantity.literal(:weak, 1)))
    assert next.reactions.pending == []
  end
end
