defmodule Spire.CodecTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Condition, Effect, Program, Quantity, State, Zones}

  defp state do
    State.new(%{"player" => Actor.new(:player, 5, 10, energy: 3)}, -1)
    |> State.put_zones("player", Zones.new(draw: ["a", "b"], discard: ["c"]))
  end

  defp rule do
    amount = Quantity.literal(:block, 1) |> Quantity.scale(2)

    condition =
      Condition.all([
        Condition.compare(:lt, Quantity.resource("player", :hp), Quantity.literal(:hp, 10)),
        Condition.negate(Condition.any([]))
      ])

    Program.sequence([
      Effect.spend_energy("player", Quantity.literal(:energy, 1)),
      Program.conditional(
        condition,
        Program.repeat(Quantity.literal(:count, 2), Effect.gain_block("player", amount))
      ),
      Effect.draw("player", Quantity.literal(:count, 2))
    ])
  end

  test "rules round-trip without dropping nested conditions, repeats or numeric units" do
    encoded = Codec.encode_rule(rule())
    assert Codec.decode_rule(encoded) == rule()
    assert Codec.encode_rule(Codec.decode_rule(encoded)) == encoded
    assert :json.decode(encoded)["schema_version"] == 13
    assert Program.mechanics(Codec.decode_rule(encoded)) == Program.mechanics(rule())
  end

  test "full state round-trips for trusted workers, separately from public observations" do
    encoded = Codec.encode_state(state())
    assert Codec.decode_state(encoded) == state()
    assert Codec.encode_state(Codec.decode_state(encoded)) == encoded
    refute Map.has_key?(State.observe(state()), :rng)
    assert :json.decode(encoded)["payload"]["rng"] == state().rng.state
    expected = Program.run(state(), rule())

    tasks =
      for _ <- 1..4 do
        Task.async(fn ->
          Program.run(Codec.decode_state(encoded), Codec.decode_rule(Codec.encode_rule(rule())))
        end)
      end

    assert Enum.all?(Task.await_many(tasks), &(&1 == expected))
  end

  test "schemas reject unknown operations, fields and unit mismatches without creating atoms" do
    encoded = rule() |> Codec.encode_rule() |> :json.decode()
    bad = put_in(encoded, ["payload", "op"], "execute_arbitrary_code")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    assert_raise ArgumentError, fn -> Codec.decode_rule(Codec.encode_state(state())) end
    bad = Map.put(encoded, "schema_version", 999)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    read = Quantity.resource("player", :block) |> then(&Quantity.as(:damage, &1))
    effect = Effect.damage("player", read) |> Codec.encode_rule() |> :json.decode()
    bad = put_in(effect, ["payload", "amount", "input", "unit"], "hp")

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    bad = Map.put(encoded["payload"], "silently_ignored_condition", true)
    bad = Map.put(encoded, "payload", bad)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end
  end
end
