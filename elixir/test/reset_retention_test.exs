defmodule Spire.ResetRetentionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Effect,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  @fixtures __DIR__
            |> Path.join("fixtures/reset_retention.json")
            |> File.read!()
            |> :json.decode()
  defp power(key \\ "retention"), do: Power.new(key, [], reset_retention: [:block])

  defp apply_power(state, definition, amount, op \\ :apply_power),
    do:
      elem(
        Program.run(
          state,
          PowerChange.new(op, "p", definition, Quantity.literal(:count, amount))
        ),
        0
      )

  defp start(state) do
    state =
      Reactions.register(
        state,
        "before-draw-boundary",
        Trigger.new(:turn_start_before_draw, Program.sequence([]))
      )

    Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
      hand_size: 1
    )
    |> Combat.start()
  end

  test "80 actual Python reset boundaries preserve only enabled live Block" do
    assert length(@fixtures["cases"]) == 80

    for example <- @fixtures["cases"] do
      state =
        State.new(
          %{
            "p" => Actor.new(:player, 10, 10, energy: example["energy"], block: example["block"]),
            "e" => Actor.new(:enemy, 100, 100)
          },
          example["seed"]
        )
        |> State.put_zones("p", Zones.new(draw_blocked: example["draw_blocked"]))

      state = if example["retain"], do: apply_power(state, power(), 1), else: state
      {started, trace} = start(state)
      expected = example["after"]
      actor = State.actor!(started.state, "p")
      assert {actor.block, actor.energy} == {expected["block"], expected["energy"]}
      assert State.zones!(started.state, "p").draw_blocked == expected["draw_blocked"]
      assert started.state.rng.state == expected["rng_state"]
      reset = Enum.find(trace, &(&1.op == :turn_reset))
      assert reset.before.block == example["block"]
      assert reset.after.block == actor.block
      assert length(Reactions.available(started.state)) == 1
      assert Codec.decode_combat(Codec.encode_combat(started)) == started
      assert State.actor!(state, "p").block == example["block"]
    end
  end

  test "stacking and independent sources preserve the live remainder without creating gain events" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 20),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new())
      |> apply_power(power(), 3)
      |> apply_power(power("other"), 1)

    {damaged, _} = Program.run(state, Effect.damage("p", Quantity.literal(:damage, 3)))
    watch = Trigger.new(:block_gained, Effect.gain_energy("p", Quantity.literal(:energy, 1)))
    damaged = Reactions.register(damaged, "gain-watcher", watch)
    {started, _} = start(damaged)
    assert State.actor!(started.state, "p").block == 17
    assert State.actor!(started.state, "p").energy == 3
    assert Enum.map(started.state.reactions.pending, & &1.trigger) == ["before-draw-boundary"]
    assert Power.mechanics(power()) == Power.mechanics(power("unfamiliar"))

    assert Power.mechanics(power()).reset_retention |> hd() |> Map.fetch!(:amount) ==
             Quantity.mechanics(Quantity.resource(Spire.Target.relative(:self), :block))
  end

  test "removing the last source restores ordinary reset and invalid retention resources are rejected" do
    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 5),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new())
      |> apply_power(power(), 2)

    removed = apply_power(state, power(), 2, :remove_power)
    {started, _} = start(removed)
    assert State.actor!(started.state, "p").block == 0
    assert_raise ArgumentError, fn -> Power.new("bad", [], reset_retention: [:block, :block]) end
    assert_raise ArgumentError, fn -> Power.new("bad", [], reset_retention: [:hp]) end
  end
end
