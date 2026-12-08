defmodule Spire.EnergyTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Effect, Program, Quantity, Resolver, State}

  defp state(energy), do: State.new(%{"player" => Actor.new(:player, 5, 10, energy: energy)})

  test "gains cap at six and losses stop at zero, preserving unrelated resources" do
    for energy <- 0..6, amount <- [0, 1, 3, 6, 100] do
      quantity = Quantity.literal(:energy, amount)

      for {effect, expected} <- [
            {Effect.gain_energy("player", quantity), min(6, energy + amount)},
            {Effect.lose_energy("player", quantity), max(0, energy - amount)}
          ] do
        {next, result} = Resolver.resolve(state(energy), effect)
        assert State.actor!(next, "player").energy == expected
        assert State.actor!(next, "player").hp == 5
        assert result.energy_change == expected - energy
        assert Resolver.preview(state(energy), effect) == result
      end
    end
  end

  test "payments require full affordability, unlike loss effects" do
    for energy <- 0..6, amount <- 0..7 do
      effect = Effect.spend_energy("player", Quantity.literal(:energy, amount))

      if amount <= energy do
        {next, _} = Resolver.resolve(state(energy), effect)
        assert State.actor!(next, "player").energy == energy - amount
      else
        assert_raise ArgumentError, "insufficient Energy for payment", fn ->
          Resolver.resolve(state(energy), effect)
        end
      end
    end
  end

  test "costs and resource-scaled gains compose in execution order" do
    payment = Effect.spend_energy("player", Quantity.literal(:energy, 2))
    double = Effect.gain_energy("player", Quantity.resource("player", :energy))
    {a, _} = Program.run(state(3), Program.sequence([payment, double]))
    {b, _} = Program.run(state(3), Program.sequence([double, payment]))
    assert State.actor!(a, "player").energy == 2
    assert State.actor!(b, "player").energy == 4

    refute Effect.mechanics(payment) ==
             Effect.mechanics(Effect.lose_energy("player", payment.amount))
  end
end
