defmodule Spire.InfiniteBladesPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Choices,
    Codec,
    Combat,
    Effect,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Shivs,
    State,
    Target,
    Trigger,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.{Accuracy, InfiniteBlades}

  @fixtures __DIR__
            |> Path.join("fixtures/infinite_blades.json")
            |> File.read!()
            |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)

  defp change(n, op \\ :apply_power),
    do: PowerChange.new(op, "p", InfiniteBlades.definition(), count(n))

  defp event(owner \\ "p"), do: Event.new(:turn_start, owner, count(1))

  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })

  defp assert_snapshot(state, expected) do
    p = State.actor!(state, "p")
    e = State.actor!(state, "e")

    assert {e.hp, e.block, e.vulnerable, p.weak, p.energy} ==
             {expected["hp"], expected["block"], expected["vulnerable"], expected["weak"],
              expected["energy"]}

    assert Shivs.count(state, "p") == expected["stored"]

    excess =
      if state.pending_choice,
        do: Quantity.evaluate(state.pending_choice.spec.count, state),
        else: 0

    assert excess == expected["excess"]
    assert TurnStats.get(state, "p").cards_played == expected["cards"]
    assert TurnStats.get(state, "p").attacks_played == expected["attacks"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "72 actual Python callbacks compare stack-scaled gains and overflow outcomes" do
    assert length(@fixtures["cases"]) == 72
    assert Powers.fetch!("BGInfinite Blades") == InfiniteBlades.definition()

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, strength: 2, weak: 1),
            "e" => Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)
          },
          example["seed"]
        )
        |> Shivs.put("p", example["initial"])

      {state, _} =
        Program.run(
          state,
          Program.sequence([
            change(example["stacks"]),
            PowerChange.new(:apply_power, "p", Accuracy.definition(), count(example["accuracy"]))
          ])
        )

      queued = Reactions.record(state, event())
      [id] = Reactions.available(queued)

      {waiting, trace} =
        Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id, combat: true)

      expected = Choices.result(waiting, trace)
      assert Reactions.preview(queued, id, combat: true) == expected
      assert_snapshot(waiting, example["after_trigger"])

      done =
        Enum.reduce(example["decisions"], waiting, fn decision, current ->
          selected = if decision == "use", do: ["e"], else: []

          {next, trace} =
            Choices.resolve(Codec.decode_state(Codec.encode_state(current)), selected,
              combat: true
            )

          assert Choices.preview(current, selected, combat: true) == Choices.result(next, trace)
          next
        end)

      assert_snapshot(done, example["settled"])
      assert done.powers["p"]["BGInfinite Blades"].stacks == example["stacks"]
    end
  end

  test "normal draw abilities see the old pool before Infinite Blades, and overflow blocks Play" do
    probe =
      Card.new("probe", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        intrinsic: [
          Trigger.new(
            :card_drawn,
            Effect.gain_block(
              Target.relative(:self),
              Quantity.as(:block, Quantity.resource(Target.relative(:self), :shivs))
            )
          )
        ]
      )

    catalog = Catalog.new([probe], %{"probe" => "probe"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new(draw: ["probe"], known_top: ["probe"]))
      |> Shivs.put("p", 4)

    {state, _} = Program.run(state, change(2))

    {combat, _} =
      Combat.start(
        Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])}, hand_size: 1)
      )

    [draw_id] = Reactions.available(combat.state)
    assert hd(combat.state.reactions.pending).body.op == :gain_block
    {combat, _} = Combat.step(combat, {:reaction, draw_id})
    assert State.actor!(combat.state, "p").block == 4
    assert Shivs.count(combat.state, "p") == 4
    assert combat.state.die.locked
    [power_id] = Reactions.available(combat.state)
    {waiting, _} = Combat.step(combat, {:reaction, power_id})

    assert Combat.legal_actions(waiting) == [
             {:choose_shiv_overflow, []},
             {:choose_shiv_overflow, ["e"]}
           ]

    assert waiting.phase == :play
    preview = Combat.preview(waiting, {:choose_shiv_overflow, []})

    {done, trace} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:choose_shiv_overflow, []})

    assert preview == %{observation: Combat.observe(done), trace: trace}
    assert done.phase == :play
    assert Shivs.count(done.state, "p") == 5
    assert State.actor!(done.state, "p").block == 4
  end

  test "repeated turns retain the pool and the Power, opening overflow only when needed" do
    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
      |> State.put_zones("p", Zones.new())

    {combat, _} =
      Combat.start(
        Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
          hand_size: 1
        )
      )

    {state, _} = Program.run(combat.state, change(2))

    Enum.reduce([2, 4, 5], %{combat | state: state}, fn expected, current ->
      {waiting, _} = Combat.step(current, :end_turn)
      [id] = Reactions.available(waiting.state)
      {next, _} = Combat.step(waiting, {:reaction, id})

      next =
        if next.state.pending_choice do
          {settled, _} = Combat.step(next, {:choose_shiv_overflow, []})
          settled
        else
          next
        end

      assert next.phase == :play
      assert Shivs.count(next.state, "p") == expected
      assert next.state.powers["p"]["BGInfinite Blades"].stacks == 2
      assert Codec.decode_combat(Codec.encode_combat(next)) == next
      next
    end)
  end

  test "owner scope, captured stacks, removal and living-enemy guards use shared trigger rules" do
    {state, _} = Program.run(initial(), change(1))
    assert Reactions.available(Reactions.record(state, event("q"))) == []
    queued = Reactions.record(state, event())
    {changed, _} = Program.run(queued, change(2))
    assert changed.powers["p"]["BGInfinite Blades"].stacks == 3
    {removed, _} = Program.run(changed, change(3, :remove_power))
    [id] = Reactions.available(removed)
    {done, _} = Reactions.resolve(removed, id)
    assert Shivs.count(done, "p") == 1
    assert done.powers == %{}
    dead = State.put_actor(state, "e", Actor.new(:enemy, 0, 100))
    assert Reactions.available(Reactions.record(dead, event())) == []
    dead_queued = State.put_actor(queued, "e", Actor.new(:enemy, 0, 100))
    [id] = Reactions.available(dead_queued)
    {skipped, trace} = Reactions.resolve(dead_queued, id)
    assert Shivs.count(skipped, "p") == 0
    assert hd(trace).op == :reaction_skipped

    assert Power.mechanics(%{InfiniteBlades.definition() | key: "renamed"}) ==
             Power.mechanics(InfiniteBlades.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end
end
