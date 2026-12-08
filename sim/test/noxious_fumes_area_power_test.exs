defmodule Spire.NoxiousFumesAreaPowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Choices,
    Codec,
    Effect,
    EnemyLayout,
    Event,
    Poison,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State
  }

  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.{Distraction, NoxiousFumesArea}

  @fixtures __DIR__
            |> Path.join("fixtures/noxious_fumes_area.json")
            |> File.read!()
            |> :json.decode()
  defp initial(seed \\ 0) do
    actors = for i <- 0..3, into: %{}, do: {"e#{i}", Actor.new(:enemy, 100, 100)}

    State.new(
      Map.merge(actors, %{"p" => Actor.new(:player, 10, 10), "q" => Actor.new(:player, 10, 10)}),
      seed
    )
    |> EnemyLayout.put_row("e2", 1)
    |> EnemyLayout.put_row("e3", 2)
    |> EnemyLayout.put_boss("e3")
  end

  defp count(n), do: Quantity.literal(:count, n)

  defp change(n, op \\ :apply_power),
    do: PowerChange.new(op, "p", NoxiousFumesArea.definition(), count(n))

  defp event(owner \\ "p"), do: Event.new(:turn_start, owner, count(1))

  defp waiting(state) do
    queued = Reactions.record(state, event())
    [id] = Reactions.available(queued)
    {waiting, trace} = Reactions.resolve(queued, id)
    assert Reactions.preview(queued, id) == Choices.result(waiting, trace)
    waiting
  end

  test "16 Python callbacks and all 48 row choices compare targeted additions and Boss inclusion" do
    assert length(@fixtures["cases"]) == 16
    assert Enum.sum(Enum.map(@fixtures["cases"], &length(&1["choices"]))) == 48
    assert Powers.fetch!("BGNoxiousFumesAOE") == NoxiousFumesArea.definition()

    for example <- @fixtures["cases"] do
      {state, _} =
        Program.run(
          initial(example["seed"]),
          Effect.apply_poison("e2", Quantity.literal(:poison, example["existing"]))
        )

      state =
        if example["dead"] == 1,
          do: State.put_actor(state, "e1", Actor.new(:enemy, 0, 100)),
          else: state

      {state, _} = Program.run(state, change(example["stacks"]))
      waiting = waiting(state)
      assert Choices.available(waiting) == Enum.map(example["targets"], &"e#{&1}")

      for result <- example["choices"] do
        target = "e#{result["target"]}"
        {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), target)

        assert Choices.preview(waiting, target) == %{
                 observation: State.observe(done),
                 trace: trace
               }

        for {enemy, i} <- Enum.with_index(result["after"]["enemies"]) do
          assert Poison.count(done, "e#{i}") == enemy["poison"]
          assert State.actor!(done, "e#{i}").hp == enemy["hp"]
        end

        assert done.rng.state == result["after"]["rng_state"]
        assert done.powers["p"]["BGNoxiousFumesAOE"].stacks == example["stacks"]
      end
    end
  end

  test "queued stacks survive reapplication and removal but row choices use living members" do
    {state, _} = Program.run(initial(), change(1))
    assert Reactions.available(Reactions.record(state, event("q"))) == []
    queued = Reactions.record(state, event())
    {queued, _} = Program.run(queued, change(2))
    {queued, _} = Program.run(queued, change(3, :remove_power))

    queued =
      queued
      |> State.put_actor("e0", Actor.new(:enemy, 0, 100))
      |> State.put_actor("e1", Actor.new(:enemy, 0, 100))

    [id] = Reactions.available(queued)
    {waiting, _} = Reactions.resolve(queued, id)
    assert Choices.available(waiting) == ["e2", "e3"]
    {done, _} = Choices.resolve(waiting, "e2")
    assert done.poison == %{"e2" => 1, "e3" => 1}
    assert done.powers == %{}
    dead = Enum.reduce(0..3, state, &State.put_actor(&2, "e#{&1}", Actor.new(:enemy, 0, 100)))
    assert Reactions.available(Reactions.record(dead, event())) == []

    assert Power.mechanics(%{NoxiousFumesArea.definition() | key: "renamed"}) ==
             Power.mechanics(NoxiousFumesArea.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end

  test "row-choice previews stop at scarce allocation; one actual addition triggers Distraction once" do
    {state, _} =
      Program.run(
        initial(42),
        Program.sequence([
          change(2),
          PowerChange.new(:apply_power, "p", Distraction.definition(), count(2)),
          Effect.apply_poison("e2", Quantity.literal(:poison, 29))
        ])
      )

    # Resolve the setup token's reaction and reset its allowance before the turn-start fact.
    [id] = Reactions.available(state)
    {state, _} = Reactions.resolve(state, id)
    state = state |> Reactions.reset_turn() |> State.put_actor("p", Actor.new(:player, 10, 10))
    waiting = waiting(state)
    preview = Choices.preview(waiting, "e0")
    assert preview.status == :requires_chance
    assert preview.blocked_effect.targets == ["e0", "e1", "e3"]
    assert preview.observation.poison == %{"e2" => 29}
    {done, trace} = Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), "e0")
    assert Enum.any?(trace, &(&1.op == :allocate_poison))
    assert Poison.remaining(done) == 0
    assert State.actor!(done, "p").block == 0
    [id] = Reactions.available(done)
    {done, _} = Reactions.resolve(done, id)
    assert State.actor!(done, "p").block == 2
  end
end
