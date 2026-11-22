defmodule Spire.OpeningDrawCallbacksTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Actor,
    Catalog,
    Codec,
    Combat,
    Die,
    DieControl,
    Effect,
    PowerChange,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(control?) do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "dazed" => "BGDazed",
        "void" => "BGVoidCard",
        "filler" => "BGStrike_R"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, miracles: 4),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(draw: ["filler", "void", "dazed"], known_top: ["dazed", "void", "filler"])
      )
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.Evolve.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {initial, _} =
      Program.run(
        initial,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FeelNoPain.definition(),
          Quantity.literal(:count, 1)
        )
      )

    initial =
      Reactions.register(
        initial,
        "start-miracle",
        Trigger.new(:turn_start, Effect.gain_miracles("p", Quantity.literal(:count, 1)))
      )

    initial =
      if control?,
        do: DieControl.register(initial, "control", DieControl.new(:select)),
        else: initial

    Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
      phase: :play,
      turn: 1,
      hand_size: 2
    )
  end

  defp drain(combat) do
    case Reactions.available(combat.state) do
      [] ->
        combat

      [id | _] ->
        {next, _} = Combat.step(combat, {:reaction, id})
        drain(next)
    end
  end

  test "mandatory opening payment happens now while ordinary draw and Exhaust abilities await die lock" do
    {modifying, _} = Combat.step(build(true), :end_turn)
    assert modifying.phase == :die_modify
    refute modifying.state.die.locked
    assert State.actor!(modifying.state, "p").energy == 2
    assert State.actor!(modifying.state, "p").block == 0
    assert State.actor!(modifying.state, "p").miracles == 4
    assert State.zones!(modifying.state, "p").hand == ["dazed"]
    assert State.zones!(modifying.state, "p").supply == ["void"]
    assert length(modifying.state.reactions.pending) == 3
    refute Enum.any?(Combat.legal_actions(modifying), &match?({:reaction, _}, &1))
    restored = Codec.decode_combat(Codec.encode_combat(modifying))
    face = if restored.state.die.face == 6, do: 1, else: 6
    action = {:die_control, "control", face}
    {selected, trace} = Combat.step(restored, action)

    assert Combat.preview(restored, action) == %{
             observation: Combat.observe(selected),
             trace: trace
           }

    assert State.actor!(selected.state, "p").block == 0
    {locked, _} = Combat.step(selected, :lock_die)
    assert locked.state.die.locked
    assert locked.state.die.face == face
    assert Enum.all?(Combat.legal_actions(locked), &match?({:reaction, _}, &1))
    done = drain(locked)
    assert done.phase == :play
    assert State.actor!(done.state, "p").energy == 2
    assert State.actor!(done.state, "p").block == 1
    assert State.actor!(done.state, "p").miracles == 5
    assert State.zones!(done.state, "p").hand == ["dazed", "filler"]
    assert State.zones!(done.state, "p").supply == ["void"]
  end

  test "without die controls the opening callbacks are offered only after automatic lock" do
    {waiting, _} = Combat.step(build(false), :end_turn)
    assert waiting.state.die.locked
    assert State.actor!(waiting.state, "p").energy == 2
    assert State.actor!(waiting.state, "p").block == 0
    assert State.zones!(waiting.state, "p").hand == ["dazed"]
    assert drain(waiting).phase == :play
  end

  test "known opening callbacks execute in preview before the unrevealed die outcome" do
    preview = Combat.preview(build(true), :end_turn)
    assert preview.status == :requires_chance
    assert preview.observation.state.actors["p"].energy == 2
    assert preview.observation.state.actors["p"].block == 0
    assert preview.observation.state.zones["p"].supply == ["void"]
    assert preview.observation.state.zones["p"].hand == ["dazed"]
    assert preview.observation.state.die.face == nil
  end
end
