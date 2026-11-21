defmodule Spire.TriggerActorRoleTest do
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

  @fixtures __DIR__
            |> Path.join("fixtures/enemy_debuff_trigger.json")
            |> File.read!()
            |> :json.decode()
  defp count(n), do: Quantity.literal(:count, n)
  defp block(n), do: Effect.gain_block("p", Quantity.literal(:block, n))

  defp initial,
    do:
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "q" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })

  test "12 actual Python Distraction sequences compare enemy-only positive events, limits and 60 resource checkpoints" do
    assert length(@fixtures["cases"]) == 12

    for example <- @fixtures["cases"] do
      state =
        State.new(initial().actors, example["seed"])
        |> State.put_actor("p", Actor.new(:player, 10, 10, block: example["block"]))

      state =
        if example["capped"] do
          {state, _} =
            Program.run(
              state,
              Program.sequence([
                Effect.apply_weak("e", Quantity.literal(:weak, 3)),
                Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 3)),
                Effect.apply_poison("e", Quantity.literal(:poison, 30))
              ])
            )

          state
        else
          state
        end

      state =
        Reactions.register(
          state,
          "enemy-only",
          Trigger.new(:debuff_applied, block(2), actor_role: :enemy, max_per_turn: 1)
        )

      attempts = [
        Effect.apply_weak("p", Quantity.literal(:weak, 1)),
        Effect.apply_weak("e", Quantity.literal(:weak, 1)),
        Effect.apply_weak("e", Quantity.literal(:weak, 1)),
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
              {done, trace} = Reactions.resolve(queued, id)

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
        assert Codec.decode_state(Codec.encode_state(done)) == done
        done
      end)
    end
  end

  test "nil, player and enemy filters select event actors without relying on instance names" do
    state =
      initial()
      |> Reactions.register("any", Trigger.new(:debuff_applied, block(1)))
      |> Reactions.register("player", Trigger.new(:debuff_applied, block(1), actor_role: :player))
      |> Reactions.register("enemy", Trigger.new(:debuff_applied, block(1), actor_role: :enemy))

    for {actor, expected} <- [{"p", ["any", "player"]}, {"e", ["any", "enemy"]}] do
      queued = Reactions.record(state, Event.new(:debuff_applied, actor, count(1)))
      assert Enum.map(queued.reactions.pending, & &1.trigger) |> Enum.sort() == expected
    end
  end

  test "actor-role, bound actor and physical-card filters are conjunctive" do
    trigger =
      Trigger.new(:card_played, block(1),
        actor: Target.relative(:self),
        actor_role: :player,
        card: "copy"
      )
      |> Trigger.bind_targets(%{self: "p"})

    state = Reactions.register(initial(), "filtered", trigger)

    for {actor, card, fires} <- [{"q", "copy", false}, {"p", "other", false}, {"p", "copy", true}] do
      queued = Reactions.record(state, Event.new(:card_played, actor, count(1), card))
      assert Reactions.available(queued) != [] == fires
    end

    assert Codec.decode_trigger(Codec.encode_trigger(trigger)) == trigger
    assert Trigger.mechanics(trigger).actor_role == :player
  end

  test "a filtered Power preserves stack snapshots and usage through reapplication, resetting only next turn" do
    power =
      Power.new("filtered", [
        Trigger.new(
          :debuff_applied,
          Effect.gain_block(Target.relative(:self), Quantity.as(:block, Quantity.power(:stacks))),
          actor_role: :enemy,
          max_per_turn: 1
        )
      ])

    {state, _} = Program.run(initial(), PowerChange.new(:apply_power, "p", power, count(2)))
    {state, _} = Program.run(state, Effect.apply_weak("p", Quantity.literal(:weak, 1)))
    assert Reactions.available(state) == []
    {queued, _} = Program.run(state, Effect.apply_weak("e", Quantity.literal(:weak, 1)))
    {queued, _} = Program.run(queued, PowerChange.new(:apply_power, "p", power, count(1)))
    [id] = Reactions.available(queued)
    {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
    assert State.actor!(done, "p").block == 2
    {done, _} = Program.run(done, Effect.apply_vulnerable("e", Quantity.literal(:vulnerable, 1)))
    assert Reactions.available(done) == []

    {next, _} =
      Program.run(Reactions.reset_turn(done), Effect.apply_weak("e", Quantity.literal(:weak, 1)))

    [id] = Reactions.available(next)
    {next, _} = Reactions.resolve(next, id)
    assert State.actor!(next, "p").block == 5
  end

  test "missing and arbitrary role strings are rejected in worker exchange" do
    trigger = Trigger.new(:debuff_applied, block(1), actor_role: :enemy)
    document = Codec.encode_trigger(trigger) |> :json.decode()

    for payload <- [
          Map.delete(document["payload"], "actor_role"),
          Map.put(document["payload"], "actor_role", "monster_code")
        ] do
      bad = Map.put(document, "payload", payload)

      assert_raise ArgumentError, fn ->
        Codec.decode_trigger(IO.iodata_to_binary(:json.encode(bad)))
      end
    end

    assert_raise ArgumentError, fn ->
      Trigger.new(:debuff_applied, block(1), actor_role: :unknown)
    end
  end
end
