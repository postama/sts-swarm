defmodule Spire.HpLossBudgetTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Effect,
    HpLossCap,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    Resolver,
    State,
    Trigger,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/hp_loss_budgets.json")
            |> File.read!()
            |> :json.decode()
  defp power(limit),
    do:
      Power.new("budget", [],
        max_stacks: 1,
        duration: :next_turn,
        hp_loss_cap: HpLossCap.new(Quantity.literal(:hp, limit))
      )

  defp initial(block, seed \\ 0),
    do:
      State.new(
        %{"p" => Actor.new(:player, 10, 10, block: block), "e" => Actor.new(:enemy, 100, 100)},
        seed
      )
      |> State.put_zones("p", Zones.new())

  test "96 actual Python sequences cover prior loss, absorption, healing, reapplication and expiry" do
    assert length(@fixtures["cases"]) == 96

    for example <- @fixtures["cases"] do
      definition = power(example["limit"])

      Enum.reduce(example["checkpoints"], initial(example["block"], example["seed"]), fn expected,
                                                                                         state ->
        next =
          case expected["op"] do
            "reset" ->
              state =
                Reactions.register(
                  state,
                  "reset-boundary",
                  Trigger.new(:turn_start_before_draw, Program.sequence([]))
                )

              combat =
                Combat.new(
                  state,
                  Catalog.new([], %{}),
                  "p",
                  ["e"],
                  %{"e" => Program.sequence([])},
                  hand_size: 1
                )

              {started, _} = Combat.start(combat)
              [id] = Reactions.available(started.state)

              elem(Reactions.resolve(started.state, id), 0)
              |> Reactions.unregister("reset-boundary")

            "apply" ->
              elem(
                Program.run(
                  state,
                  PowerChange.new(
                    :apply_power,
                    "p",
                    definition,
                    Quantity.literal(:count, expected["amount"])
                  )
                ),
                0
              )

            "damage" ->
              elem(
                Program.run(
                  state,
                  Effect.damage("p", Quantity.literal(:damage, expected["amount"]))
                ),
                0
              )

            "loss" ->
              elem(
                Program.run(
                  state,
                  Effect.lose_hp("p", Quantity.literal(:hp, expected["amount"]))
                ),
                0
              )

            "heal" ->
              elem(
                Program.run(state, Effect.heal("p", Quantity.literal(:hp, expected["amount"]))),
                0
              )
          end

        actor = State.actor!(next, "p")

        assert {actor.hp, actor.block, actor.hp_lost_this_turn, actor.hp_loss_cap_remaining} ==
                 {expected["hp"], expected["block"], expected["lost_this_turn"],
                  if(expected["remaining"] == :null, do: nil, else: expected["remaining"])}

        assert Map.has_key?(Map.get(next.powers, "p", %{}), definition.key) == expected["active"]
        assert next.rng.state == expected["rng_state"]
        assert Codec.decode_state(Codec.encode_state(next)) == next
        next
      end)
    end
  end

  test "simultaneous resource batches consume the budget once before their event window" do
    state = initial(2)

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", power(1), Quantity.literal(:count, 1))
      )

    state = Reactions.register(state, "loss", Trigger.new(:hp_lost, Program.sequence([])))

    {next, results} =
      Resolver.resolve_batch(state, [
        Effect.damage("p", Quantity.literal(:damage, 5)),
        Effect.lose_hp("p", Quantity.literal(:hp, 5))
      ])

    assert Enum.map(results, & &1.hp_lost) == [1, 0]
    assert State.actor!(next, "p").block == 0
    assert State.actor!(next, "p").hp == 9
    assert State.actor!(next, "p").hp_lost_this_turn == 1
    assert State.actor!(next, "p").hp_loss_cap_remaining == 0
    assert length(Reactions.available(next)) == 1
  end

  test "a repeated hit group, direct loss and healing share actual-loss accounting" do
    state = initial(2)

    {state, _} =
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", power(1), Quantity.literal(:count, 1))
      )

    hits = Program.hits("e", ["p"], [Quantity.literal(:damage, 1)], Quantity.literal(:count, 5))
    {hit, trace} = Program.run(state, hits)
    assert State.actor!(hit, "p").hp == 9
    assert Enum.filter(trace, &(&1.op == :hit)) |> Enum.map(& &1.hp_lost) == [0, 0, 1, 0, 0]
    {healed, _} = Program.run(hit, Effect.heal("p", Quantity.literal(:hp, 3)))
    {done, result} = Resolver.resolve(healed, Effect.lose_hp("p", Quantity.literal(:hp, 9)))
    assert result.hp_lost == 0
    assert State.actor!(done, "p").hp == 10
    assert State.actor!(done, "p").hp_lost_this_turn == 1
    assert Quantity.evaluate(Quantity.resource("p", :hp_lost_this_turn), done) == 1
    assert Program.preview(state, hits) == %{observation: State.observe(hit), trace: trace}
  end
end
