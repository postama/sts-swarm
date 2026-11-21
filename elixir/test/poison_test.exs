defmodule Spire.PoisonTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Card,
    Catalog,
    Codec,
    Combat,
    Effect,
    Event,
    Poison,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/poison.json") |> File.read!() |> :json.decode()
  defp amount(n), do: Quantity.literal(:poison, n)
  defp apply_to(id, n), do: Effect.apply_poison(id, amount(n))
  defp event, do: Event.new(:turn_end, "p", Quantity.literal(:count, 1))

  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e0" => Actor.new(:enemy, 100, 100),
        "e1" => Actor.new(:enemy, 100, 100),
        "e2" => Actor.new(:enemy, 100, 100)
      })

  defp snapshot(state, expected) do
    for {result, i} <- Enum.with_index(expected["enemies"]) do
      enemy = State.actor!(state, "e#{i}")

      assert {enemy.hp, enemy.block, Poison.count(state, "e#{i}")} ==
               {result["hp"], result["block"], result["poison"]}
    end

    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "72 Python scenarios compare three applications sharing thirty tokens and two persistent HP-loss callbacks" do
    assert length(@fixtures["cases"]) == 72

    for example <- @fixtures["cases"] do
      actors =
        Map.new(0..2, &{"e#{&1}", Actor.new(:enemy, 100, 100, block: 7)})
        |> Map.put("p", Actor.new(:player, 10, 10))

      state = State.new(actors, example["seed"])

      state =
        Enum.with_index(example["amounts"])
        |> Enum.reduce(state, fn {n, i}, current ->
          rule = apply_to("e#{i}", n)
          {next, trace} = Program.run(current, Codec.decode_rule(Codec.encode_rule(rule)))

          assert Program.preview(current, rule) == %{
                   observation: State.observe(next),
                   trace: trace
                 }

          snapshot(next, Enum.at(example["checkpoints"], i))
          next
        end)

      Enum.reduce(Enum.drop(example["checkpoints"], 3), state, fn expected, current ->
        queued = Reactions.record(current, event())

        done =
          case Reactions.available(queued) do
            [] ->
              queued

            [id] ->
              {next, trace} =
                Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)

              assert Reactions.preview(queued, id) == %{
                       observation: State.observe(next),
                       trace: trace
                     }

              next
          end

        snapshot(done, expected)
        done
      end)
    end
  end

  test "defeat frees the shared pool and defeated enemies ignore later applications" do
    {state, _} =
      Program.run(initial(), Program.sequence([apply_to("e0", 20), apply_to("e1", 20)]))

    assert state.poison == %{"e0" => 20, "e1" => 10}
    {state, trace} = Program.run(state, apply_to("e2", 5))
    assert hd(trace).change == 0
    {state, death_trace} = Program.run(state, Effect.lose_hp("e0", Quantity.literal(:hp, 100)))
    assert hd(death_trace).tokens_cleared.poison == 20
    assert Poison.count(state, "e0") == 0
    {state, trace} = Program.run(state, apply_to("e2", 25))
    assert hd(trace).change == 20
    assert state.poison == %{"e1" => 10, "e2" => 20}
    {done, trace} = Program.run(state, apply_to("e0", 10))
    assert hd(trace).ignored_defeated_target
    assert done.poison == state.poison
    assert_raise ArgumentError, fn -> Program.run(state, apply_to("p", 1)) end
  end

  test "Poison bypasses Block and produces HP-loss facts without hit or damage-loss facts" do
    state = State.put_actor(initial(), "e0", Actor.new(:enemy, 100, 100, block: 7, vulnerable: 2))
    {state, _} = Program.run(state, apply_to("e0", 3))

    state =
      state
      |> Reactions.register(
        "hp",
        Trigger.new(:hp_lost, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )
      |> Reactions.register(
        "damage",
        Trigger.new(:damage_hp_lost, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
      )
      |> Reactions.register(
        "hit",
        Trigger.new(:hit_received, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
      )

    [id] = Reactions.available(Reactions.record(state, event()))
    {done, trace} = Reactions.resolve(Reactions.record(state, event()), id)
    assert State.actor!(done, "e0").hp == 97
    assert State.actor!(done, "e0").block == 7
    assert State.actor!(done, "e0").vulnerable == 2
    assert Poison.count(done, "e0") == 3
    assert Enum.map(done.reactions.pending, & &1.trigger) == ["hp"]
    refute Enum.any?(trace, &(&1.op in [:hit, :damage]))
  end

  test "the common end-turn window permits choosing Poison before or after another ability" do
    {state, _} = Program.run(initial(), apply_to("e0", 1))
    state = Reactions.register(state, "boost", Trigger.new(:turn_end, apply_to("e0", 2)))
    queued = Reactions.record(state, event())
    assert length(Reactions.available(queued)) == 2

    for {first_trigger, hp} <- [{"@poison/proc", 99}, {"boost", 97}] do
      first = Enum.find(queued.reactions.pending, &(&1.trigger == first_trigger))
      {next, _} = Reactions.resolve(queued, first.id)
      [second] = Reactions.available(next)
      {done, _} = Reactions.resolve(next, second)
      assert State.actor!(done, "e0").hp == hp
      assert Poison.count(done, "e0") == 3
    end
  end

  test "lethal end-turn Poison resolves before discard and prevents enemy actions" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))
    catalog = Catalog.new([idle], %{"held" => "idle"})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 2, 2, block: 5)})
      |> State.put_zones("p", Zones.new(hand: ["held"]))

    {state, _} = Program.run(state, apply_to("e", 2))
    state = %{state | die: %Spire.Die{face: 1, initial: 1, locked: true}}
    attack = Program.hits("e", ["p"], [Quantity.literal(:damage, 99)])
    combat = Combat.new(state, catalog, "p", ["e"], %{"e" => attack}, phase: :play, turn: 1)
    {waiting, _} = Combat.step(combat, :end_turn)
    [{:reaction, id}] = Combat.legal_actions(waiting)
    preview = Combat.preview(waiting, {:reaction, id})
    {won, trace} = Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:reaction, id})
    assert preview == %{observation: Combat.observe(won), trace: trace}
    assert won.phase == :won
    assert State.actor!(won.state, "p").hp == 10
    assert State.zones!(won.state, "p").hand == ["held"]
    assert won.state.poison == %{}
    refute Map.has_key?(won.state.reactions.triggers, "@poison/proc")
    assert Codec.decode_combat(Codec.encode_combat(won)) == won
  end

  test "one proc handles every poisoned enemy and clears defeated pools before deferred HP-loss abilities" do
    state =
      initial()
      |> State.put_actor("e0", Actor.new(:enemy, 1, 100))
      |> State.put_actor("e1", Actor.new(:enemy, 2, 100))

    {state, _} = Program.run(state, Program.sequence([apply_to("e0", 1), apply_to("e1", 2)]))

    state =
      Reactions.register(
        state,
        "hp",
        Trigger.new(:hp_lost, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )

    {done, _} = Program.run(state, Poison.proc())
    assert State.actor!(done, "e0").hp == 0
    assert State.actor!(done, "e1").hp == 0
    assert done.poison == %{}
    assert length(done.reactions.pending) == 2
    assert length(Enum.uniq(Enum.map(done.reactions.pending, & &1.batch))) == 1
  end

  test "typed Poison reads, fixed worker rules and shared-pool state invariants are serialized strictly" do
    rule =
      Program.sequence([
        apply_to("e0", 2),
        Effect.lose_hp("e0", Quantity.as(:hp, Quantity.resource("e0", :poison)))
      ])

    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    {state, _} = Program.run(initial(), rule)
    assert State.actor!(state, "e0").hp == 98
    assert State.observe(state).poison_rules.capacity == %{op: :literal, unit: :poison, value: 30}
    document = Codec.encode_state(state) |> :json.decode()

    for pool <- [
          %{"p" => 1},
          %{"missing" => 1},
          %{"e0" => 0},
          %{"e0" => -1},
          %{"e0" => 31},
          %{"e0" => 20, "e1" => 20}
        ] do
      bad = put_in(document, ["payload", "poison"], pool)

      assert_raise ArgumentError, fn ->
        Codec.decode_state(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    proc_doc = Codec.encode_rule(Poison.proc()) |> :json.decode()
    bad = put_in(proc_doc, ["payload", "ignores_block"], false)

    assert_raise ArgumentError, fn ->
      Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
    end

    pool_doc = put_in(document, ["payload", "poison"], %{})

    assert_raise ArgumentError, fn ->
      Codec.decode_state(IO.iodata_to_binary(:json.encode(pool_doc)))
    end
  end
end
