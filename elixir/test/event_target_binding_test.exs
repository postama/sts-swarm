defmodule Spire.EventTargetBindingTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Condition,
    Deferred,
    Effect,
    EnemySelection,
    Event,
    Poison,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/hit_target_trigger.json")
            |> File.read!()
            |> :json.decode()
  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "a" => Actor.new(:enemy, 10, 10),
        "b" => Actor.new(:enemy, 10, 10)
      })

  defp count(n), do: Quantity.literal(:count, n)

  defp living(target),
    do: Condition.compare(:gt, Quantity.resource(target, :hp), Quantity.literal(:hp, 0))

  test "64 actual Python Envenom callbacks compare generic two-hit target binding with blocked, zero and lethal hits" do
    assert length(@fixtures["cases"]) == 64
    target = Target.event(:target)

    probe =
      Power.new("probe", [
        Trigger.new(
          :hit_dealt,
          Effect.apply_poison(target, Quantity.as(:poison, Quantity.power(:stacks))),
          actor: Target.relative(:self),
          condition: living(target),
          resolution_condition: living(target)
        )
      ])

    for example <- @fixtures["cases"] do
      actors =
        for i <- 0..1,
            into: %{},
            do:
              {"e#{i}", Actor.new(:enemy, example["hp"], example["hp"], block: example["block"])}

      state =
        State.new(Map.put(actors, "p", Actor.new(:player, 10, 10, energy: 1)), example["seed"])
        |> State.put_zones("p", Zones.new(hand: ["probe"]))

      {state, _} =
        Program.run(state, PowerChange.new(:apply_power, "p", probe, count(example["stacks"])))

      targets = if example["area"], do: EnemySelection.all(), else: ["e0"]

      card =
        Card.new(
          "probe",
          Quantity.literal(:energy, 1),
          :attack,
          Program.hits("p", targets, [Quantity.literal(:damage, example["damage"])], count(2))
        )

      {queued, _} =
        CardPlay.play(
          state,
          Catalog.new([card], %{"probe" => "probe"}),
          "p",
          Action.play_card("probe")
        )

      assert queued.poison == %{}

      done =
        Enum.reduce(queued.reactions.pending, queued, fn _, current ->
          [id | _] = Reactions.available(current)
          {next, trace} = Reactions.resolve(Codec.decode_state(Codec.encode_state(current)), id)

          assert Reactions.preview(current, id) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          next
        end)

      for {expected, i} <- Enum.with_index(example["after"]["enemies"]) do
        actual = State.actor!(done, "e#{i}")

        assert {actual.hp, actual.block, Poison.count(done, "e#{i}")} ==
                 {expected["hp"], expected["block"], expected["poison"]}
      end

      assert State.zones!(done, "p").discard == example["after"]["discard"]
      assert done.rng.state == example["after"]["rng_state"]
    end
  end

  test "event actors and quantities capture identities while bound resource reads remain live" do
    actor = Target.event(:actor)

    trigger =
      Trigger.new(
        :debuff_applied,
        Effect.gain_block(actor, Quantity.as(:block, Quantity.resource(actor, :weak)))
      )

    assert Trigger.bind_targets(trigger, %{self: "q"}) == trigger
    state = Reactions.register(initial(), "recipient", trigger)
    {queued, _} = Program.run(state, Effect.apply_weak("p", Quantity.literal(:weak, 1)))
    {queued, _} = Program.run(queued, Effect.apply_weak("q", Quantity.literal(:weak, 2)))
    {queued, _} = Program.run(queued, Effect.apply_weak("p", Quantity.literal(:weak, 1)))

    done =
      Enum.reduce(1..3, queued, fn _, current ->
        [id | _] = Reactions.available(current)
        {next, _} = Reactions.resolve(current, id)
        next
      end)

    assert State.actor!(done, "p").block == 4
    assert State.actor!(done, "q").block == 2
    assert Program.mechanics(trigger.body).target == %{event_binding: :actor}
  end

  test "ordinary resource loss emits no hit target, while a non-card Shiv captures its actual recipient" do
    target = Target.event(:target)

    state =
      Reactions.register(
        initial(),
        "target",
        Trigger.new(
          :hit_dealt,
          Effect.apply_poison(target, Quantity.literal(:poison, 1)),
          actor: "p"
        )
      )

    {state, _} =
      Program.run(
        state,
        Program.sequence([
          Effect.damage("a", Quantity.literal(:damage, 1)),
          Effect.lose_hp("a", Quantity.literal(:hp, 1)),
          Program.hits("q", ["b"], [Quantity.literal(:damage, 1)])
        ])
      )

    assert Reactions.available(state) == []
    state = Spire.Shivs.put(state, "p", 1)
    {queued, _} = Program.run(state, Spire.Shivs.use("p", "b"))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id)
    assert done.poison == %{"b" => 1}
  end

  test "queued target guards recheck the captured recipient rather than another living enemy" do
    target = Target.event(:target)

    state =
      Reactions.register(
        initial(),
        "hit",
        Trigger.new(
          :hit_dealt,
          Effect.apply_poison(target, Quantity.literal(:poison, 1)),
          actor: "p",
          condition: living(target),
          resolution_condition: living(target)
        )
      )

    {queued, _} = Program.run(state, Program.hits("p", ["a"], [Quantity.literal(:damage, 1)]))
    {queued, _} = Program.run(queued, Effect.lose_hp("a", Quantity.literal(:hp, 10)))
    [id] = Reactions.available(queued)
    {done, trace} = Reactions.resolve(queued, id)
    assert hd(trace).op == :reaction_skipped
    assert done.poison == %{}
    assert State.actor!(done, "b").hp == 10
  end

  test "nested future triggers own their event bindings and do not inherit the outer recipient" do
    target = Target.event(:target)

    future =
      Trigger.new(:hit_dealt, Effect.apply_poison(target, Quantity.literal(:poison, 1)),
        actor: "p"
      )

    outer = Trigger.new(:hit_dealt, Deferred.new(future), actor: "p", max_per_combat: 1)

    {queued, _} =
      Program.run(
        Reactions.register(initial(), "outer", outer),
        Program.hits("p", ["a"], [Quantity.literal(:damage, 1)])
      )

    [id] = Reactions.available(queued)
    {installed, _} = Reactions.resolve(queued, id)
    assert installed.reactions.triggers["@scheduled/0"].body.target == target
    {queued, _} = Program.run(installed, Program.hits("p", ["b"], [Quantity.literal(:damage, 1)]))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
    assert done.poison == %{"b" => 1}
  end

  test "missing event targets fail explicitly, unknown event references are rejected and definitions exchange" do
    trigger =
      Trigger.new(
        :hit_dealt,
        Effect.apply_poison(Target.event(:target), Quantity.literal(:poison, 1))
      )

    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
    state = Reactions.register(initial(), "target", trigger)

    assert_raise ArgumentError, fn ->
      Reactions.record(state, Event.new(:hit_dealt, "p", Quantity.literal(:damage, 0)))
    end

    assert_raise KeyError, fn ->
      Reactions.record(
        state,
        Event.new(:hit_dealt, "p", Quantity.literal(:damage, 0), nil, "missing")
      )
    end

    assert_raise ArgumentError, fn ->
      Trigger.new(:hit_dealt, trigger.body, actor: Target.event(:actor))
    end

    document = :json.decode(Codec.encode_trigger(trigger))

    for bad <- [
          put_in(document, ["payload", "body", "target", "event_binding"], "source_code"),
          put_in(document, ["payload", "body", "target", "extra"], true)
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_trigger(IO.iodata_to_binary(:json.encode(bad)))
      end
    end
  end
end
