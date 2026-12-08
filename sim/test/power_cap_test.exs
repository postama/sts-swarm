defmodule Spire.PowerCapTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Effect,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger
  }

  @fixtures __DIR__ |> Path.join("fixtures/power_caps.json") |> File.read!() |> :json.decode()
  defp state(seed \\ 0),
    do: State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)}, seed)

  defp change(power, amount, op \\ :apply_power),
    do: PowerChange.new(op, "p", power, Quantity.literal(:count, amount))

  defp stacks(state), do: get_in(state.powers, ["p", "capped", :stacks]) || 0

  test "64 Python applications compare saturation, zero grants and exact resource consequences" do
    assert length(@fixtures["cases"]) == 64

    for example <- @fixtures["cases"] do
      power = Power.new("capped", [], max_stacks: example["cap"])
      {initial, _} = Program.run(state(example["seed"]), change(power, example["initial"]))
      {done, trace} = Program.run(initial, change(power, example["addition"]))
      assert stacks(initial) == example["before"]
      assert stacks(done) == example["after"]
      [result] = trace
      assert result.stack_change == example["after"] - example["before"]
      assert result.amount == example["addition"]
      assert done.rng.state == example["rng_state"]

      assert Program.preview(initial, change(power, example["addition"])) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done

      assert Codec.decode_rule(Codec.encode_rule(change(power, example["addition"]))) ==
               change(power, example["addition"])

      assert Power.mechanics(power).max_stacks == %{
               op: :literal,
               unit: :count,
               value: example["cap"]
             }

      assert Power.mechanics(%{power | key: "renamed"}) == Power.mechanics(power)
    end
  end

  test "capped live trigger bindings and queued snapshots retain their distinct stack amounts" do
    own = Target.relative(:self)

    power =
      Power.new(
        "capped",
        [
          Trigger.new(
            :turn_end,
            Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
            actor: own
          )
        ],
        max_stacks: 3
      )

    event = Event.new(:turn_end, "p", Quantity.literal(:count, 1))
    {initial, _} = Program.run(state(), change(power, 2))
    queued = Reactions.record(initial, event)
    {updated, _} = Program.run(queued, change(power, 10))
    assert stacks(updated) == 3
    [id] = Reactions.available(updated)
    {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(updated)), id)
    assert State.actor!(done, "p").block == 2
    queued = Reactions.record(done, event)
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id)
    assert State.actor!(done, "p").block == 5
    {done, _} = Program.run(done, change(power, 2, :remove_power))
    assert stacks(done) == 1
    {done, _} = Program.run(done, change(power, 99, :remove_power))
    assert stacks(done) == 0
    assert Reactions.available(Reactions.record(done, event)) == []
  end

  test "uncapped Powers remain unbounded and strict schemas reject invalid caps or over-cap state" do
    uncapped = Power.new("capped", [])
    {done, _} = Program.run(state(), change(uncapped, 1001))
    assert stacks(done) == 1001
    assert Power.mechanics(uncapped).max_stacks == nil
    assert Codec.decode_state(Codec.encode_state(done)) == done

    for invalid <- [0, -1, 1.0, true, "3"] do
      assert_raise ArgumentError, fn -> Power.new("bad", [], max_stacks: invalid) end
    end

    power = Power.new("capped", [], max_stacks: 3)
    assert_raise ArgumentError, fn -> Program.run(done, change(power, 1)) end
    {valid, _} = Program.run(state(), change(power, 3))
    document = :json.decode(Codec.encode_state(valid))

    for bad <- [
          Map.put(document, "schema_version", 30),
          put_in(document, ["payload", "powers", "p", "capped", "stacks"], 4),
          put_in(
            document,
            ["payload", "powers", "p", "capped", "definition", "max_stacks", "value"],
            0
          ),
          put_in(
            document,
            ["payload", "powers", "p", "capped", "definition", "max_stacks", "unit"],
            "damage"
          ),
          update_in(
            document,
            ["payload", "powers", "p", "capped", "definition"],
            &Map.delete(&1, "max_stacks")
          )
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end
end
