defmodule Spire.AreaPoisonTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Condition,
    Effect,
    EnemyEffect,
    EnemyLayout,
    EnemySelection,
    Poison,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger
  }

  @fixtures __DIR__ |> Path.join("fixtures/area_poison.json") |> File.read!() |> :json.decode()
  defp initial(seed \\ 0) do
    actors = for i <- 0..3, into: %{}, do: {"e#{i}", Actor.new(:enemy, 100, 100)}

    State.new(Map.put(actors, "p", Actor.new(:player, 10, 10)), seed)
    |> EnemyLayout.put_row("e2", 1)
    |> EnemyLayout.put_row("e3", 2)
    |> EnemyLayout.put_boss("e3")
  end

  defp area(n, selection \\ EnemySelection.row("e0")),
    do: EnemyEffect.new(selection, :apply_poison, Quantity.literal(:poison, n))

  defp add(state, id, n),
    do: elem(Program.run(state, Effect.apply_poison(id, Quantity.literal(:poison, n))), 0)

  test "48 actual Python non-scarce area callbacks compare row, Boss, defeated exclusions, pool and RNG" do
    assert length(@fixtures["cases"]) == 48

    for example <- @fixtures["cases"] do
      state = initial(example["seed"]) |> add("e2", example["existing"])

      state =
        if example["dead"] == 1,
          do: State.put_actor(state, "e1", Actor.new(:enemy, 0, 100)),
          else: state

      selection =
        if example["scope"] == "enemy_row",
          do: EnemySelection.row("e0"),
          else: EnemySelection.all()

      rule = area(example["amount"], selection)
      {done, trace} = Program.run(state, rule)

      for {expected, i} <- Enum.with_index(example["after"]["enemies"]) do
        assert Poison.count(done, "e#{i}") == expected["poison"]
        assert State.actor!(done, "e#{i}").hp == expected["hp"]
      end

      assert done.rng.state == example["after"]["rng_state"]
      assert Program.preview(state, rule) == %{observation: State.observe(done), trace: trace}
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "scarcity randomly selects recipients, preserves capacity and replays in independent workers" do
    recipients =
      for seed <- 0..63 do
        state = initial(seed) |> add("e2", 29)
        {done, trace} = Program.run(state, area(2))
        assert Poison.remaining(done) == 0
        assert Poison.count(done, "e2") == 29
        assert Enum.map(["e0", "e1", "e3"], &Poison.count(done, &1)) |> Enum.sort() == [0, 0, 1]
        assert Enum.all?(done.actors, fn {_, a} -> a.hp == a.max_hp end)
        assert done.rng != state.rng
        assert hd(trace).op == :allocate_poison
        assert Enum.sort(hd(trace).target_order) == ["e0", "e1", "e3"]
        assert Enum.filter(trace, &(&1.op == :apply_poison)) |> Enum.map(& &1.change) == [1, 0, 0]

        if seed == 42 do
          payload = Codec.encode_state(state)
          body = Codec.encode_rule(area(2))

          tasks =
            for _ <- 1..3,
                do:
                  Task.async(fn ->
                    Program.run(Codec.decode_state(payload), Codec.decode_rule(body))
                  end)

          assert Enum.map(tasks, &Task.await/1) == List.duplicate({done, trace}, 3)
          reordered = %{state | actors: state.actors |> Enum.reverse() |> Map.new()}
          assert Program.run(reordered, area(2)) == {done, trace}
        end

        hd(trace).target_order |> hd()
      end

    assert Enum.uniq(recipients) |> Enum.sort() == ["e0", "e1", "e3"]

    {done, trace} = Program.run(initial(42) |> add("e2", 27), area(2))
    assert Poison.remaining(done) == 0
    assert Enum.filter(trace, &(&1.op == :apply_poison)) |> Enum.map(& &1.change) == [2, 1, 0]
  end

  test "previews expose the random policy and public capacity but no RNG result; known prefix is preserved" do
    body =
      Program.sequence([
        Effect.apply_poison("e2", Quantity.literal(:poison, 29)),
        area(2),
        Effect.gain_block("p", Quantity.literal(:block, 5))
      ])

    previews =
      for seed <- [0, 42] do
        preview = Program.preview(initial(seed), body)
        assert preview.status == :requires_chance
        assert preview.observation.poison == %{"e2" => 29}
        assert length(preview.trace) == 1
        assert preview.blocked_effect.targets == ["e0", "e1", "e3"]
        assert preview.blocked_effect.pool_remaining == 1
        assert preview.blocked_effect.amount_per_target == 2
        assert preview.blocked_effect.effect.scarce_allocation == :random_target_order
        refute Map.has_key?(preview.blocked_effect, :target_order)
        preview
      end

    assert hd(previews) == List.last(previews)
    {done, _} = Program.run(initial(42), body)
    assert State.actor!(done, "p").block == 5
  end

  test "full capacity, zero grants, one target and sufficient supply are deterministic" do
    for {state, rule} <- [
          {initial() |> add("e2", 30), area(3)},
          {initial() |> add("e2", 29), area(0)},
          {initial()
           |> add("e2", 29)
           |> State.put_actor("e0", Actor.new(:enemy, 0, 100))
           |> State.put_actor("e1", Actor.new(:enemy, 0, 100)), area(3)},
          {initial() |> add("e2", 24), area(2)}
        ] do
      {done, trace} = Program.run(state, rule)
      assert done.rng == state.rng
      refute Enum.any?(trace, &(&1.op == :allocate_poison))
      assert Program.preview(state, rule) == %{observation: State.observe(done), trace: trace}
    end
  end

  test "positive additions share one event window after all targets change" do
    state =
      initial()
      |> Reactions.register(
        "each",
        Trigger.new(:debuff_applied, Effect.gain_block("p", Quantity.literal(:block, 1)),
          actor_role: :enemy,
          condition:
            Condition.compare(:eq, Quantity.resource("e3", :poison), Quantity.literal(:poison, 2))
        )
      )

    {queued, _} = Program.run(state, area(2))
    assert length(Reactions.available(queued)) == 3
    assert Enum.map(queued.reactions.pending, & &1.batch) |> Enum.uniq() |> length() == 1
    assert State.actor!(queued, "p").block == 0

    capped =
      initial()
      |> add("e2", 29)
      |> Reactions.register(
        "each",
        Trigger.new(:debuff_applied, Effect.gain_block("p", Quantity.literal(:block, 1)))
      )

    {queued, _} = Program.run(capped, area(2))
    assert length(Reactions.available(queued)) == 1
  end

  test "strict exchange requires the allocation convention and correct unit" do
    rule = area(2)
    assert Codec.decode_rule(Codec.encode_rule(rule)) == rule
    doc = :json.decode(Codec.encode_rule(rule))

    for bad <- [
          update_in(doc, ["payload", "effect"], &Map.delete(&1, "scarce_allocation")),
          put_in(doc, ["payload", "effect", "scarce_allocation"], "sorted_ids"),
          put_in(doc, ["payload", "effect", "amount", "unit"], "block")
        ] do
      assert_raise ArgumentError, fn ->
        Codec.decode_rule(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert State.observe(initial()).poison_rules.scarce_area_allocation == :random_target_order
  end
end
