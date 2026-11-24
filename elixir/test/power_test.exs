defmodule Spire.PowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Condition,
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

  @fixtures __DIR__ |> Path.join("fixtures/powers.json") |> File.read!() |> :json.decode()

  defp state,
    do: State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})

  defp power do
    own = Target.relative(:self)

    Power.new("group", [
      Trigger.new(
        :card_exhausted,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end

  defp change(power, amount, op \\ :apply_power),
    do: PowerChange.new(op, "p", power, Quantity.literal(:count, amount))

  defp event, do: Event.new(:card_exhausted, "p", Quantity.literal(:count, 1), "c")

  test "12 stacked outcomes agree with Python except the documented player Block cap" do
    for example <- @fixtures["cases"] do
      initial =
        State.put_actor(state(), "p", Actor.new(:player, 10, 10, block: example["initial_block"]))

      {applied, _} = Program.run(initial, change(power(), example["stacks"]))

      next =
        Enum.reduce(1..example["events"], applied, fn _, s ->
          queued = Reactions.record(s, event())
          [id] = Reactions.available(queued)
          {resolved, _} = Reactions.resolve(queued, id)
          resolved
        end)

      assert State.actor!(next, "p").block == example["expected_block"]
      assert next.powers["p"]["group"].stacks == example["stacks"]
    end
  end

  test "applications combine into one trigger and exact public consequences" do
    {one, _} = Program.run(state(), change(power(), 1))
    rule = Program.sequence([change(power(), 2), change(power(), 1, :remove_power)])
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {two, trace} = Program.run(one, rule)
    assert Program.preview(one, rule) == %{observation: State.observe(two), trace: trace}
    assert two.powers["p"]["group"].stacks == 2
    assert map_size(two.reactions.triggers) == 1
    queued = Reactions.record(two, event())
    [id] = Reactions.available(queued)
    {resolved, _} = Reactions.resolve(queued, id)
    assert State.actor!(resolved, "p").block == 2
    assert Codec.decode_state(Codec.encode_state(queued)) == queued
  end

  test "queued snapshots survive additions and removal while future matches stop" do
    {one, _} = Program.run(state(), change(power(), 1))
    queued = Reactions.record(one, event())
    {three, _} = Program.run(queued, change(power(), 2))
    three = Reactions.record(three, event())
    {removed, _} = Program.run(three, change(power(), 99, :remove_power))
    assert removed.powers == %{}
    assert removed.reactions.triggers == %{}
    assert length(Reactions.record(removed, event()).reactions.pending) == 2
    [first, second] = removed.reactions.pending
    {after_first, _} = Reactions.resolve(removed, first.id)
    assert State.actor!(after_first, "p").block == 1
    {after_second, _} = Reactions.resolve(after_first, second.id)
    assert State.actor!(after_second, "p").block == 4
    assert Codec.decode_state(Codec.encode_state(removed)) == removed
  end

  test "stack predicates bind with typed counts and limits stay on the Power instance" do
    own = Target.relative(:self)

    trigger =
      Trigger.new(:turn_start, Effect.gain_energy(own, Quantity.literal(:energy, 1)),
        actor: own,
        max_per_turn: 1,
        condition: Condition.compare(:gte, Quantity.power(:stacks), Quantity.literal(:count, 2))
      )

    p = Power.new("threshold", [trigger])
    {one, _} = Program.run(state(), change(p, 1))
    ev = Event.new(:turn_start, "p", Quantity.literal(:count, 1))
    assert Reactions.record(one, ev).reactions.pending == []
    {two, _} = Program.run(one, change(p, 1))
    queued = Reactions.record(two, ev)
    assert length(queued.reactions.pending) == 1
    {three, _} = Program.run(queued, change(p, 1))
    assert length(Reactions.record(three, ev).reactions.pending) == 1

    assert hd(Power.mechanics(p).triggers).condition.arguments |> hd() |> Map.fetch!(:op) ==
             :power
  end

  test "group identity does not dispatch behavior and conflicting definitions are rejected" do
    p = power()
    other = %{p | key: "independent"}
    assert Power.mechanics(other) == Power.mechanics(p)
    {next, _} = Program.run(state(), Program.sequence([change(p, 1), change(other, 2)]))
    assert Reactions.record(next, event()) |> Reactions.available() |> length() == 2
    conflict = Power.new(p.key, [])
    assert_raise ArgumentError, fn -> Program.run(next, change(conflict, 1)) end

    assert_raise KeyError, fn ->
      Power.new("invalid-target", [
        Trigger.new(
          :turn_start,
          Effect.damage(Target.relative(:target), Quantity.literal(:damage, 1))
        )
      ])
    end

    assert_raise ArgumentError, fn ->
      Power.new("invalid-copy", [
        Trigger.new(
          :card_drawn,
          Program.sequence([]),
          card: "specific-copy"
        )
      ])
    end
  end

  test "renaming powers leaves card and change mechanics invariant while Codec retains identity" do
    original = power()
    renamed = %{original | key: "renamed"}
    first = change(original, 1)
    second = change(renamed, 1)
    assert PowerChange.mechanics(first) == PowerChange.mechanics(second)
    card = Spire.Card.new("card", Quantity.literal(:energy, 1), :power, Program.sequence([first]))
    other = %{card | key: "renamed-card", body: Program.sequence([second])}
    assert Spire.Card.mechanics(card) == Spire.Card.mechanics(other)
    for item <- [card, other], do: assert(Codec.decode_card(Codec.encode_card(item)) == item)
    for item <- [first, second], do: assert(Codec.decode_rule(Codec.encode_rule(item)) == item)
  end

  test "worker exchange retains independent identities in nested and queued rules" do
    original = power()
    renamed = %{original | key: "same-mechanics-other-group"}
    body = Program.sequence([change(original, 1), change(renamed, 2)])
    trigger = Trigger.new(:turn_start, body, actor: "p")
    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger

    queued =
      state()
      |> Reactions.register("nested", trigger)
      |> Reactions.record(Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

    restored = Codec.decode_state(Codec.encode_state(queued))
    assert restored == queued
    [id] = Reactions.available(restored)
    {done, _} = Reactions.resolve(restored, id)
    assert done.powers["p"][original.key].stacks == 1
    assert done.powers["p"][renamed.key].stacks == 2
  end

  test "worker exchange rejects stack values inconsistent with installed abilities" do
    {applied, _} = Program.run(state(), change(power(), 1))
    document = Codec.encode_state(applied) |> :json.decode()
    bad = put_in(document, ["payload", "powers", "p", "group", "stacks"], 2)

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
    end
  end

  test "public living-enemy counts guard Power matching and recheck before resolution" do
    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    p =
      Power.new("alive-only", [
        Trigger.new(
          :card_exhausted,
          Effect.gain_energy(Target.relative(:self), Quantity.literal(:energy, 1)),
          condition: living,
          resolution_condition: living
        )
      ])

    {applied, _} = Program.run(state(), change(p, 1))
    queued = Reactions.record(applied, event())
    [id] = Reactions.available(queued)
    {dead, _} = Program.run(queued, Effect.lose_hp("e", Quantity.literal(:hp, 20)))
    {skipped, trace} = Reactions.resolve(dead, id)
    assert Enum.any?(trace, &match?(%{op: :reaction_skipped}, &1))
    assert State.actor!(skipped, "p").energy == 0
    assert Reactions.record(skipped, event()).reactions.pending == []
    assert Codec.decode_state(Codec.encode_state(queued)) == queued

    more = %{
      applied
      | actors: Map.put(applied.actors, "extra", Actor.new(:enemy, 1, 1)),
        enemy_layout: %{
          applied.enemy_layout
          | rows: Map.put(applied.enemy_layout.rows, "extra", 0)
        }
    }

    assert Quantity.evaluate(Quantity.shared(:living_enemy_count), more) == 2
  end

  test "per-stack Power reactions share one simultaneous window without scaling one body" do
    owner = Target.relative(:self)
    body = Effect.gain_energy(owner, Quantity.as(:energy, Quantity.power(:stacks)))
    trigger = Trigger.new(:turn_start, body, actor: owner)
    definition = Power.new("multi", [trigger], trigger_resolution: :per_stack)
    initial = State.new(%{"p" => Actor.new(:player, 4, 4)})
    rule = PowerChange.new(:apply_power, "p", definition, Quantity.literal(:count, 2))
    {installed, _} = Program.run(initial, rule)

    pending =
      Reactions.record(installed, Spire.Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

    assert Spire.Codec.decode_state(Spire.Codec.encode_state(pending)) == pending
    [first, second] = Reactions.available(pending)
    {half, _} = Reactions.resolve(pending, second)
    assert State.actor!(half, "p").energy == 1
    assert Reactions.available(half) == [first]
    {done, _} = Reactions.resolve(half, first)
    assert State.actor!(done, "p").energy == 2
  end
end
