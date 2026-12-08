defmodule Spire.ActivePowerTest do
  use ExUnit.Case, async: true

  alias Spire.{
    ActivePower,
    Actor,
    Catalog,
    Codec,
    Combat,
    Condition,
    Die,
    Effect,
    Event,
    Power,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Target,
    Trigger,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/active_powers.json") |> File.read!() |> :json.decode()

  defp power(limit \\ 1, key \\ "active") do
    own = Target.relative(:self)

    Power.new(key, [],
      active:
        Trigger.new(
          :turn_end,
          Effect.gain_energy(own, Quantity.as(:energy, Quantity.power(:stacks))),
          actor: own,
          max_per_turn: limit
        )
    )
  end

  defp initial(energy \\ 0, seed \\ 0) do
    State.new(
      %{"p" => Actor.new(:player, 10, 10, energy: energy), "e" => Actor.new(:enemy, 100, 100)},
      seed
    )
    |> State.put_zones("p", Zones.new())
  end

  defp apply_power(state, power, stacks) do
    elem(
      Program.run(
        state,
        PowerChange.new(:apply_power, "p", power, Quantity.literal(:count, stacks))
      ),
      0
    )
  end

  defp assert_snapshot(state, expected, limit) do
    id = PowerChange.active_id("p", "active")
    assert State.actor!(state, "p").energy == expected["energy"]
    assert Map.get(state.reactions.turn_uses, id, 0) == expected["used"]
    assert ActivePower.remaining(state, "p", "active") == max(0, limit - expected["used"])
    assert "active" in ActivePower.available(state, "p") == expected["available"]
    assert state.rng.state == expected["rng_state"]
    assert Codec.decode_state(Codec.encode_state(state)) == state
  end

  test "60 actual Python cases share manual allowance and one unused end-turn offer" do
    assert length(@fixtures["cases"]) == 60

    for example <- @fixtures["cases"] do
      state =
        initial(example["energy"], example["seed"])
        |> apply_power(power(example["limit"]), example["stacks"])

      state =
        Enum.reduce(example["manual"], state, fn expected, current ->
          {next, trace} = ActivePower.activate(current, "p", "active")
          assert ActivePower.preview_transition(current, "p", "active") == {next, trace}
          assert_snapshot(next, expected, example["limit"])
          next
        end)

      assert_snapshot(state, example["before_end"], example["limit"])
      queued = Reactions.record(state, Event.new(:turn_end, "p", Quantity.literal(:count, 1)))

      next =
        case Reactions.available(queued) do
          [] -> queued
          [id] -> elem(Reactions.resolve(queued, id), 0)
        end

      assert_snapshot(next, example["after_end"], example["limit"])
      reset = Reactions.reset_turn(next)
      assert ActivePower.remaining(reset, "p", "active") == example["limit"]
      assert ActivePower.available(reset, "p") == ["active"]
    end
  end

  test "reapplication preserves spent allowance and manual use broadcasts no turn-end event" do
    own = Target.relative(:self)

    extra =
      Power.new("other", [
        Trigger.new(:turn_end, Effect.lose_hp(own, Quantity.literal(:hp, 9)), actor: own)
      ])

    ready = initial() |> apply_power(power(), 1) |> apply_power(extra, 1)
    {used, _} = ActivePower.activate(ready, "p", "active")
    assert State.actor!(used, "p").hp == 10
    assert used.reactions.pending == []
    more = apply_power(used, power(), 3)
    assert more.powers["p"]["active"].stacks == 4
    assert ActivePower.available(more, "p") == []
    assert_raise ArgumentError, fn -> ActivePower.activate(more, "p", "active") end
    assert State.observe(more).powers["p"]["active"].active_uses_remaining == 0
    reset = Reactions.reset_turn(more)
    {next, _} = ActivePower.activate(reset, "p", "active")
    assert State.actor!(next, "p").energy == 5
    assert Power.mechanics(power()) == Power.mechanics(power(1, "renamed"))
  end

  test "play-phase actions, exact previews, and codecs use the same activation" do
    state =
      initial()
      |> apply_power(power(), 2)
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(state, Catalog.new([], %{}), "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    action = {:activate_power, "active"}
    assert action in Combat.legal_actions(combat)
    assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action
    {next, trace} = Combat.step(combat, action)
    assert Combat.preview(combat, action) == %{observation: Combat.observe(next), trace: trace}
    refute action in Combat.legal_actions(next)
    assert State.actor!(next.state, "p").energy == 2
    assert Codec.decode_combat(Codec.encode_combat(next)) == next
    assert Combat.legal_actions(%{combat | phase: :discard}) == []
  end

  test "event-time conditions gate manual use without reserving an allowance" do
    own = Target.relative(:self)

    active =
      Trigger.new(:turn_end, Effect.gain_energy(own, Quantity.literal(:energy, 1)),
        actor: own,
        max_per_turn: 1,
        condition:
          Condition.compare(:gt, Quantity.resource(own, :block), Quantity.literal(:block, 0))
      )

    definition = Power.new("active", [], active: active)
    blocked = initial() |> apply_power(definition, 1)
    assert ActivePower.available(blocked, "p") == []
    assert ActivePower.remaining(blocked, "p", "active") == 1
    {ready, _} = Program.run(blocked, Effect.gain_block("p", Quantity.literal(:block, 1)))
    assert ActivePower.available(ready, "p") == ["active"]
  end
end
