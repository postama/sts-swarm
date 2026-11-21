defmodule Spire.PowerReplaceTest do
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

  @fixtures __DIR__ |> Path.join("fixtures/power_replace.json") |> File.read!() |> :json.decode()
  defp state(seed \\ 42),
    do: State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 40, 40)}, seed)

  defp change(power, n),
    do: PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, n))

  test "96 Python applications distinguish replacement, addition, zero no-op and saturation" do
    for example <- @fixtures["cases"] do
      power =
        Power.new("group", [],
          max_stacks: if(example["cap"] == :null, do: nil, else: example["cap"]),
          replace_stacks_on_apply: example["replace"]
        )

      {initial, _} = Program.run(state(example["seed"]), change(power, example["initial"]))
      {done, trace} = Program.run(initial, change(power, example["application"]))
      assert (get_in(done.powers, ["p", "group", :stacks]) || 0) == example["after"]
      assert Map.has_key?(Map.get(done.powers, "p", %{}), "group") == example["present"]
      assert hd(trace).before_stacks == example["before"]
      assert hd(trace).stack_change == example["after"] - example["before"]
      assert done.rng.state == example["rng_state"]

      assert Program.preview(initial, change(power, example["application"])) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done

      assert Codec.decode_rule(Codec.encode_rule(change(power, example["application"]))) ==
               change(power, example["application"])
    end
  end

  test "queued bodies retain old counts while replacement updates future trigger bindings" do
    power =
      Power.new(
        "group",
        [
          Trigger.new(
            :turn_end,
            Effect.gain_block(
              Target.relative(:self),
              Quantity.as(:block, Quantity.power(:stacks))
            ),
            actor: Target.relative(:self)
          )
        ],
        replace_stacks_on_apply: true
      )

    {initial, _} = Program.run(state(), change(power, 3))
    queued = Reactions.record(initial, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    {replaced, _} = Program.run(queued, change(power, 1))
    [id] = Reactions.available(replaced)
    {first, _} = Reactions.resolve(replaced, id)
    assert State.actor!(first, "p").block == 3
    second = Reactions.record(first, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))
    [id] = Reactions.available(second)
    {done, _} = Reactions.resolve(second, id)
    assert State.actor!(done, "p").block == 4
    assert Power.mechanics(power) == Power.mechanics(%{power | key: "renamed"})
  end

  test "replacement metadata is strict and changes mechanics independently of group identity" do
    additive = Power.new("group", [])
    replacing = Power.new("group", [], replace_stacks_on_apply: true)
    refute Power.mechanics(additive) == Power.mechanics(replacing)
    assert_raise ArgumentError, fn -> Power.new("group", [], replace_stacks_on_apply: 1) end
    doc = change(replacing, 3) |> Codec.encode_rule() |> :json.decode()
    bad = update_in(doc, ["payload", "power"], &Map.delete(&1, "replace_stacks_on_apply"))

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end
  end
end
