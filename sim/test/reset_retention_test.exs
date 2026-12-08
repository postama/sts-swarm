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

  test "enemy powers expire at their own reset and action boundaries" do
    idle = Program.sequence([])

    initial =
      State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 10, 10, block: 5)})
      |> State.put_zones("p", Zones.new())

    powers =
      for duration <- [:next_turn, :after_reset, :end_turn] do
        power =
          Power.new(Atom.to_string(duration), [],
            duration: duration,
            reset_retention: if(duration == :after_reset, do: [:block], else: [])
          )

        PowerChange.new(:apply_power, "e", power, Quantity.literal(:count, 1))
      end

    {state, _} = Program.run(initial, Program.sequence(powers))
    combat = Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => idle}, hand_size: 1)
    {started, _} = Combat.start(combat)
    {next, trace} = Combat.step(started, :end_turn)
    assert next.state.powers == %{}
    assert State.actor!(next.state, "e").block == 5

    reasons =
      for %{reason: reason} <- trace,
          reason in [:next_turn_expiry, :after_reset_expiry, :end_turn_expiry],
          do: reason

    assert reasons == [:next_turn_expiry, :after_reset_expiry, :end_turn_expiry]
  end

  test "combat items share full Energy and partial Block retention through exchange" do
    own = Spire.Target.relative(:self)
    partial = Quantity.subtract(Quantity.resource(own, :block), Quantity.literal(:block, 3))
    definition = Power.new("carryover", [], reset_retention: [partial, :energy])

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, block: 7, energy: 5),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new())

    {state, _} = PowerChange.install_item(state, "p", :relic, "carryover", definition)
    assert Codec.decode_state(Codec.encode_state(state)) == state
    {started, _} = start(state)
    assert State.actor!(started.state, "p").block == 4
    assert State.actor!(started.state, "p").energy == 6

    {both, _} = start(apply_power(state, power(), 1))
    assert State.actor!(both.state, "p").block == 7

    low = State.put_actor(state, "p", Actor.new(:player, 10, 10, block: 2, energy: 1))
    {started, _} = start(low)
    assert State.actor!(started.state, "p").block == 0
    assert State.actor!(started.state, "p").energy == 4
  end

  test "skipping end-turn discard preserves ordinary cards without marking them Retained" do
    cards = [
      Spire.Card.new("ordinary", Quantity.literal(:energy, 0), :skill, Program.sequence([])),
      Spire.Card.new("retain", Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        retain: true
      )
    ]

    catalog = Catalog.new(cards, %{"a" => "ordinary", "b" => "retain"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> Map.put(:die, %Spire.Die{face: 1, initial: 1, locked: true})
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    definition = Power.new("skip discard", [], skip_end_turn_discard: true)
    {state, _} = PowerChange.install_item(state, "p", :relic, "skip", definition)
    assert Codec.decode_state(Codec.encode_state(state)) == state

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1
      )

    {next, trace} = Combat.step(combat, :end_turn)
    assert State.zones!(next.state, "p").hand == ["a", "b"]
    assert State.zones!(next.state, "p").retained == ["b"]
    assert Enum.any?(trace, &(&1 == %{op: :retain, cards: ["b"]}))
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
