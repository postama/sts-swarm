defmodule Spire.DieAbilityCopyTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Choices,
    Codec,
    Die,
    DieAbilityCopy,
    Effect,
    Power,
    Program,
    Quantity,
    Relic
  }

  alias Spire.{State, Target}

  test "copy filters eligible faces and preserves the locked die and owned trigger budgets" do
    owner = Target.relative(:self)
    energy = Effect.gain_energy(owner, q(:energy, 2))
    block = Effect.gain_block(owner, q(:block, 2))

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10)})
      |> Relic.install(
        "p",
        Relic.new("energy", Power.new("energy", [Relic.die_trigger(owner, [2], energy)]))
      )
      |> Relic.install(
        "p",
        Relic.new("block", Power.new("block", [Relic.die_trigger(owner, [3], block)]))
      )

    state = %{state | die: %Die{initial: 4, face: 4, locked: true}}
    fallback = Program.sequence([])
    rule = DieAbilityCopy.new("p", [2], fallback)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule

    {next, _} = Program.run(state, rule)
    assert State.actor!(next, "p").energy == 2
    assert State.actor!(next, "p").block == 0
    assert next.die == state.die
    assert next.reactions.combat_uses == %{}
  end

  defp q(unit, value), do: Quantity.literal(unit, value)
end
