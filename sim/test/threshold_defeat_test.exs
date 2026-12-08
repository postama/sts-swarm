defmodule Spire.ThresholdDefeatTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Codec,
    Effect,
    Event,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Trigger
  }

  @fixtures __DIR__
            |> Path.join("fixtures/threshold_defeat.json")
            |> File.read!()
            |> :json.decode()

  test "112 actual Python threshold cases distinguish non-damage defeat and official token cleanup" do
    assert length(@fixtures["cases"]) == 112

    for example <- @fixtures["cases"] do
      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10),
          "e" =>
            Actor.new(:enemy, example["hp"], 20,
              block: example["block"],
              vulnerable: example["vulnerable"]
            )
        })

      effect = Effect.defeat_if_hp_at_most("e", Quantity.literal(:hp, example["threshold"]))
      assert Codec.decode_rule(Codec.encode_rule(effect)) == effect
      {done, result} = Resolver.resolve(initial, effect)
      assert State.actor!(done, "e").hp == example["after_hp"]
      assert State.actor!(done, "e").block == example["after_block"]
      assert State.actor!(done, "e").vulnerable == example["after_vulnerable"]
      assert result.defeated == example["defeated"]
      assert result.hp_lost == 0
      assert result.hp_removed == example["hp"] - example["after_hp"]
      assert result.block_consumed == 0

      assert Enum.map(Event.from_consequence(result), & &1.type) ==
               if(example["defeated"], do: [:actor_defeated], else: [])

      {same, trace} = Program.run(initial, effect)
      assert same == done
      assert Program.preview(initial, effect) == %{observation: State.observe(done), trace: trace}
      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end

  test "defeat returns scarce Poison without creating damage, HP-loss or Block-break callbacks" do
    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 7, 20, block: 5, strength: 3, weak: 1, vulnerable: 2),
        "other" => Actor.new(:enemy, 20, 20)
      })

    {initial, _} =
      Resolver.resolve(initial, Effect.apply_poison("e", Quantity.literal(:poison, 5)))

    initial =
      Enum.reduce(
        [:actor_defeated, :hp_lost, :damage_hp_lost, :block_broken, :hit_received],
        initial,
        fn event, state ->
          Reactions.register(
            state,
            Atom.to_string(event),
            Trigger.new(event, Program.sequence([]), actor: "e")
          )
        end
      )

    effect = Effect.defeat_if_hp_at_most("e", Quantity.literal(:hp, 7))
    {done, result} = Resolver.resolve(initial, effect)
    assert result.tokens_cleared == %{block: 5, strength: 3, weak: 1, vulnerable: 2, poison: 5}
    assert done.poison == %{}
    assert Enum.map(done.reactions.pending, & &1.trigger) == ["actor_defeated"]
    assert State.outcome(done) == :ongoing
    {again, result} = Resolver.resolve(done, effect)
    assert result.defeated == false
    assert length(again.reactions.pending) == 1

    assert_raise ArgumentError, fn ->
      Resolver.resolve(initial, Effect.defeat_if_hp_at_most("p", Quantity.literal(:hp, 10)))
    end
  end

  test "ordinary damage and direct loss publish exactly one shared defeat fact" do
    initial = State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 2, 20)})

    for effect <- [
          Effect.damage("e", Quantity.literal(:damage, 2)),
          Effect.lose_hp("e", Quantity.literal(:hp, 2))
        ] do
      {_, result} = Resolver.resolve(initial, effect)
      assert Enum.count(Event.from_consequence(result), &(&1.type == :actor_defeated)) == 1
    end
  end
end
