defmodule Spire.DieControlTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    DieControl,
    Effect,
    EnemyMove,
    EnemyPattern,
    Program,
    Quantity,
    State,
    Target,
    Zones
  }

  @fixtures __DIR__ |> Path.join("fixtures/die_controls.json") |> File.read!() |> :json.decode()

  defp build(names, seed) do
    pattern =
      EnemyPattern.new(
        die_moves: [
          EnemyMove.new(Program.sequence([]),
            faces: [1, 2, 3],
            intent: Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 1))
          ),
          EnemyMove.new(Program.sequence([]),
            faces: [4, 5, 6],
            intent: Effect.gain_block(Target.relative(:self), Quantity.literal(:block, 2))
          )
        ]
      )

    state =
      State.new(
        %{"player" => Actor.new(:player, 10, 10), "enemy" => Actor.new(:enemy, 10, 10)},
        seed
      )
      |> State.put_zones("player", Zones.new())

    state =
      Enum.reduce(names, state, fn name, state ->
        control =
          case name do
            "up" -> DieControl.new(:adjust, delta: 1)
            "down" -> DieControl.new(:adjust, delta: -1)
            "reroll" -> DieControl.new(:reroll)
            "select" -> DieControl.new(:select)
          end

        assert Codec.decode_die_control(Codec.encode_die_control(control)) == control
        DieControl.register(state, name, control)
      end)

    Combat.new(state, Catalog.new([], %{}), "player", ["enemy"], %{"enemy" => pattern})
  end

  defp available(combat) do
    Combat.legal_actions(combat)
    |> Enum.flat_map(fn
      {:die_control, "select", face} -> ["select/#{face}"]
      {:die_control, id, nil} -> [id]
      :lock_die -> ["lock"]
      _ -> []
    end)
    |> Enum.sort()
  end

  defp assert_snapshot(combat, expected, controls) do
    assert combat.state.die.face == expected["face"]
    assert combat.state.die.initial == expected["initial"]
    assert combat.state.die.locked == expected["locked"]
    assert combat.enemy_tracks["enemy"].selection.index == expected["index"]
    assert State.actor!(combat.state, "enemy").block == expected["enemy_block"]
    assert combat.state.rng.state == expected["rng_state"]
    # The Python fixtures include same-face selections, which Elixir prunes.
    assert available(combat) == List.delete(expected["available"], "select/#{expected["face"]}")

    for name <- controls do
      uses =
        if name == "select",
          do: if(expected["select_consumed"], do: 1, else: 0),
          else: expected["uses"][name]

      assert Map.get(combat.state.die_control_uses, name, 0) == uses
    end

    assert Codec.decode_combat(Codec.encode_combat(combat)) == combat
  end

  test "pre-lock adjustments, cancellations, selections and rerolls agree with Python sources" do
    for example <- @fixtures["cases"] do
      {combat, _} = Combat.start(build(example["controls"], example["seed"]))
      assert_snapshot(combat, example["initial"], example["controls"])

      Enum.reduce(example["steps"], combat, fn step, combat ->
        action =
          case step["choice"] do
            "lock" -> :lock_die
            face when is_integer(face) -> {:die_control, "select", face}
            id -> {:die_control, id, nil}
          end

        assert Codec.decode_combat_action(Codec.encode_combat_action(action)) == action

        next =
          if action == {:die_control, "select", combat.state.die.face} do
            refute action in Combat.legal_actions(combat)
            combat
          else
            preview = Combat.preview(combat, action)
            {next, trace} = Combat.step(combat, action)

            if action == {:die_control, "reroll", nil},
              do: assert(preview.status == :requires_chance),
              else: assert(preview == %{observation: Combat.observe(next), trace: trace})

            next
          end

        assert_snapshot(next, step["after"], example["controls"])
        next
      end)
    end
  end

  test "reroll preview cancels a tentative adjustment without revealing a new face" do
    {combat, _} = Combat.start(build(["up", "reroll"], 42))
    {adjusted, _} = Combat.step(combat, {:die_control, "up", nil})
    assert adjusted.state.die.pending == "up"

    assert {:chance, state, _, _} =
             DieControl.use(adjusted.state, "player", "reroll", nil, :preview)

    assert state.die.pending == nil
    assert state.die.face == adjusted.state.die.initial
    assert state.rng == adjusted.state.rng
    assert state.die_control_uses == %{"reroll" => 1}
    assert DieControl.validate_state!(state) == state
  end

  test "different starting streams replay the same explicit pair of die outcomes" do
    for example <- @fixtures["coupled_rerolls"] do
      reference = Enum.at(@fixtures["cases"], example["python_case"])
      assert example["native_seed"] != reference["seed"]
      {combat, _} = Combat.start(build(["reroll"], example["native_seed"]))
      initial = reference["initial"]
      assert combat.state.rng.state != initial["rng_state"]

      assert_snapshot(combat, %{initial | "rng_state" => example["native_rng_after_initial"]}, [
        "reroll"
      ])

      [reroll, lock] = reference["steps"]
      worker = Codec.decode_combat(Codec.encode_combat(combat))
      action = {:die_control, "reroll", nil}
      assert Spire.Consequence.preview(worker, action).status == :requires_chance
      {rerolled, _} = Combat.step(worker, action)
      assert [combat.state.die.face, rerolled.state.die.face] == example["faces"]
      rng_state = example["native_rng_after_reroll"]
      assert_snapshot(rerolled, %{reroll["after"] | "rng_state" => rng_state}, ["reroll"])

      worker = Codec.decode_combat(Codec.encode_combat(rerolled))
      {finished, _} = Combat.step(worker, :lock_die)
      assert_snapshot(finished, %{lock["after"] | "rng_state" => rng_state}, ["reroll"])
      assert Combat.observe(finished).state.die.locked
    end
  end

  test "tentative controls are reversible and only the committed provider spends a use" do
    {combat, _} = Combat.start(build(["up", "down"], 0))
    assert combat.state.die.face == 6
    assert State.actor!(combat.state, "enemy").block == 0
    {up, _} = Combat.step(combat, {:die_control, "up", nil})
    assert up.state.die.face == 1
    assert up.state.die.pending == "up"
    assert up.state.die_control_uses == %{}
    {down, _} = Combat.step(up, {:die_control, "down", nil})
    assert down.state.die.face == 5
    assert down.state.die.pending == "down"
    {locked, _} = Combat.step(down, :lock_die)
    assert locked.state.die_control_uses == %{"down" => 1}
    assert State.actor!(locked.state, "enemy").block == 2
    assert_raise ArgumentError, fn -> Combat.step(locked, {:die_control, "up", nil}) end
  end

  test "rerolls cancel tentative adjustments and spend immediately without predicting the result" do
    {combat, _} = Combat.start(build(["up", "reroll"], 0))
    {combat, _} = Combat.step(combat, {:die_control, "up", nil})
    other = %{combat | state: %{combat.state | rng: Spire.RNG.new(999)}}
    preview = Combat.preview(combat, {:die_control, "reroll", nil})
    assert preview == Combat.preview(other, {:die_control, "reroll", nil})
    assert preview.blocked_effect.outcomes == Spire.Die.outcomes()
    {next, _} = Combat.step(combat, {:die_control, "reroll", nil})
    assert next.state.die.pending == nil
    assert next.state.die.initial == next.state.die.face
    assert next.state.die_control_uses == %{"reroll" => 1}
    refute {:die_control, "reroll", nil} in Combat.legal_actions(next)
  end

  test "spent controls remain spent next round and exhausted windows can still be explicitly locked" do
    {combat, _} = Combat.start(build(["reroll"], 1))
    {combat, _} = Combat.step(combat, {:die_control, "reroll", nil})
    assert Combat.legal_actions(combat) == [:lock_die]
    {combat, _} = Combat.step(combat, :lock_die)
    {next, _} = Combat.step(combat, :end_turn)
    assert next.turn == 2
    assert next.phase == :play
    assert next.state.die_control_uses["reroll"] == 1
    assert next.state.die.locked
  end
end
