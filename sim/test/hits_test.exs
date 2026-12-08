defmodule Spire.HitsTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Program, Quantity, Resolver, State, Target}
  @fixtures __DIR__ |> Path.join("fixtures/hits.json") |> File.read!() |> :json.decode()

  test "player and enemy hit groups follow printed modifiers and preserve Python evidence" do
    for example <- @fixtures["cases"] do
      source = example["source"]
      target = if source == "player", do: "enemy", else: "player"
      source_role = if source == "player", do: :player, else: :enemy
      target_role = if source == "player", do: :enemy, else: :player

      state =
        State.new(%{
          source =>
            Actor.new(source_role, 100, 100, strength: example["strength"], weak: example["weak"]),
          target =>
            Actor.new(target_role, 100, 100,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })

      program =
        Program.hits(
          source,
          [target],
          [Quantity.literal(:damage, example["base"])],
          Quantity.literal(:count, example["hits"])
        )

      {next, trace} = Program.run(state, program, combat: true)
      expected = example["expected"]
      assert State.actor!(next, source).weak == expected["weak"]
      assert State.actor!(next, target).vulnerable == expected["vulnerable"]
      assert State.actor!(next, target).hp == expected["hp"]
      assert State.actor!(next, target).block == expected["block"]
      assert Enum.count(trace, &(&1.op == :hit)) == example["hits"]

      assert Program.preview(state, program, combat: true) == %{
               observation: State.observe(next),
               trace: trace
             }

      if example["classification"] == "python_parity", do: assert(expected == example["python"])
    end
  end

  test "all targets share the attacker's Weak and each target consumes Vulnerable only once" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 10, 10, weak: 2, strength: 2),
        "a" => Actor.new(:enemy, 20, 20, vulnerable: 1),
        "b" => Actor.new(:enemy, 20, 20)
      })

    group =
      Program.hits(
        "player",
        ["a", "b"],
        [Quantity.literal(:damage, 1)],
        Quantity.literal(:count, 2)
      )

    {next, _} = Program.run(state, group)
    assert State.actor!(next, "a").hp == 14
    assert State.actor!(next, "b").hp == 16
    assert State.actor!(next, "player").weak == 1
    assert State.actor!(next, "a").vulnerable == 0
  end

  test "hit then reapply Vulnerable preserves new tokens even when starting at the cap" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 10, 10),
        "enemy" => Actor.new(:enemy, 20, 20, vulnerable: 3)
      })

    group = Program.hits("player", ["enemy"], [Quantity.literal(:damage, 2)])
    apply = Effect.apply_vulnerable("enemy", Quantity.literal(:vulnerable, 1))
    {next, _} = Program.run(state, Program.sequence([group, apply]))
    assert State.actor!(next, "enemy").hp == 16
    assert State.actor!(next, "enemy").vulnerable == 3

    {none, _} =
      Program.run(
        State.put_actor(state, "enemy", Actor.new(:enemy, 20, 20)),
        Program.sequence([group, apply])
      )

    assert State.actor!(none, "enemy").hp == 18
    assert State.actor!(none, "enemy").vulnerable == 1
  end

  test "unmodified damage does not inherit hit modifiers or consume attack tokens" do
    state =
      State.new(%{
        "player" => Actor.new(:player, 10, 10, strength: 3, weak: 1),
        "enemy" => Actor.new(:enemy, 10, 10, vulnerable: 1)
      })

    {next, _} = Resolver.resolve(state, Effect.damage("enemy", Quantity.literal(:damage, 2)))
    assert State.actor!(next, "enemy").hp == 8
    assert State.actor!(next, "enemy").vulnerable == 1
    assert State.actor!(next, "player").weak == 1
  end

  test "zero-hit declared Attacks consume tokens without damage or hit events" do
    own = Target.relative(:self)
    target = Target.relative(:target)

    group =
      Program.hits(
        own,
        [target],
        [Quantity.as(:damage, Quantity.resource(own, :block))],
        Quantity.literal(:count, 0)
      )

    assert Codec.decode_rule(Codec.encode_rule(group)) == group

    state =
      State.new(%{
        "player" => Actor.new(:player, 10, 10, weak: 1),
        "enemy" => Actor.new(:enemy, 10, 10, vulnerable: 1)
      })

    group = Program.bind_targets(group, %{self: "player", target: "enemy"})
    {next, trace} = Program.run(state, group)
    assert State.actor!(next, "player").weak == 0
    assert State.actor!(next, "enemy").vulnerable == 0
    assert State.actor!(next, "enemy").hp == 10
    assert Enum.map(trace, & &1.op) == [:remove_weak, :remove_vulnerable]
    assert Spire.TurnStats.get(next, "player").hits_dealt == 0
    assert next.reactions.pending == []
    assert Program.preview(state, group) == %{observation: State.observe(next), trace: trace}
    assert Program.run(state, Program.repeat(Quantity.literal(:count, 0), group)) == {state, []}
  end
end
