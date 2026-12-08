defmodule Spire.DistractionPowerTest do
  use ExUnit.Case, async: true
  alias Spire.{Actor, Codec, Effect, Power, PowerChange, Program, Quantity, Reactions, State}
  alias Spire.Content.BoardGame.Powers
  alias Spire.Content.BoardGame.Powers.Distraction

  @fixtures __DIR__
            |> Path.join("fixtures/enemy_debuff_trigger.json")
            |> File.read!()
            |> :json.decode()
  defp initial,
    do: State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})

  defp change(n, op \\ :apply_power),
    do: PowerChange.new(op, "p", Distraction.definition(), Quantity.literal(:count, n))

  defp weak(target), do: Effect.apply_weak(target, Quantity.literal(:weak, 1))

  test "named Power matches 12 Python sequences and 60 token and Block checkpoints" do
    assert Powers.fetch!("BGDistractionPower") == Distraction.definition()

    for example <- @fixtures["cases"] do
      state =
        State.new(initial().actors, example["seed"])
        |> State.put_actor("p", Actor.new(:player, 10, 10, block: example["block"]))

      setup =
        if example["capped"],
          do: [
            Effect.apply_weak("e", Quantity.literal(:weak, 3)),
            Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 3)),
            Effect.apply_poison("e", Quantity.literal(:poison, 30))
          ],
          else: []

      {state, _} = Program.run(state, Program.sequence(setup ++ [change(2)]))

      attempts = [
        weak("p"),
        weak("e"),
        weak("e"),
        Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 1)),
        Effect.apply_poison("e", Quantity.literal(:poison, 1))
      ]

      Enum.zip(attempts, example["checkpoints"])
      |> Enum.reduce(state, fn {effect, expected}, current ->
        {queued, _} = Program.run(current, effect)

        done =
          case Reactions.available(queued) do
            [] ->
              queued

            [id] ->
              {done, trace} =
                Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)

              assert Reactions.preview(queued, id) == %{
                       observation: State.observe(done),
                       trace: trace
                     }

              done
          end

        p = State.actor!(done, "p")
        e = State.actor!(done, "e")

        assert {p.block, p.weak, e.weak, e.vulnerable, Spire.Poison.count(done, "e")} ==
                 {expected["block"], expected["player_weak"], expected["weak"],
                  expected["vulnerable"], expected["poison"]}

        assert done.rng.state == expected["rng_state"]
        done
      end)
    end
  end

  test "reapplication preserves captured stacks and allowance; next turn uses combined stacks" do
    {state, _} = Program.run(initial(), change(2))
    {queued, _} = Program.run(state, weak("e"))
    {queued, _} = Program.run(queued, change(2))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id)
    assert State.actor!(done, "p").block == 2
    assert done.powers["p"]["BGDistractionPower"].stacks == 4
    {done, _} = Program.run(done, weak("e"))
    assert Reactions.available(done) == []
    {next, _} = Program.run(Reactions.reset_turn(done), weak("e"))
    [id] = Reactions.available(next)
    {next, _} = Reactions.resolve(next, id)
    assert State.actor!(next, "p").block == 6
  end

  test "two applications before a token event grant four Block once" do
    {state, _} = Program.run(initial(), Program.sequence([change(2), change(2)]))
    {queued, _} = Program.run(state, weak("e"))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id)
    assert State.actor!(done, "p").block == 4
    {done, _} = Program.run(done, weak("e"))
    assert Reactions.available(done) == []
  end

  test "removal preserves queued Block but prevents future matches; mechanics ignore the name" do
    {state, _} = Program.run(initial(), change(2))
    {queued, _} = Program.run(state, weak("e"))
    {queued, _} = Program.run(queued, change(2, :remove_power))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(queued, id)
    assert State.actor!(done, "p").block == 2
    {done, _} = Program.run(Reactions.reset_turn(done), weak("e"))
    assert Reactions.available(done) == []

    assert Power.mechanics(%{Distraction.definition() | key: "renamed"}) ==
             Power.mechanics(Distraction.definition())

    assert Codec.decode_rule(Codec.encode_rule(change(2))) == change(2)
  end
end
