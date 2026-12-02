defmodule Spire.ModelObservationTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    Catalog,
    Combat,
    Die,
    Effect,
    Encounter,
    EncounterReward,
    EnemyDefinition,
    ModelObservation,
    Orbs,
    Potion,
    PotionInventory,
    Power,
    PowerChange,
    Program,
    Quantity,
    Relic,
    Run,
    RunEvent,
    RunEventDefinition,
    RunItems,
    RunMap,
    State,
    Target,
    Zones
  }

  alias Spire.Content.BoardGame.{Potions, Powers, Relics}
  alias Spire.RunMap.Room

  test "renaming definitions preserves their mechanics and model observations across entity types" do
    original = definitions("original")
    renamed = definitions("renamed")

    for {kind, mechanics} <- [
          card: &Card.mechanics/1,
          power: &Power.mechanics/1,
          potion: &Potion.mechanics/1,
          relic: &Relic.mechanics/1,
          enemy: &EnemyDefinition.mechanics/1,
          reward: &EncounterReward.mechanics/1
        ] do
      first = Map.fetch!(original, kind)
      second = Map.fetch!(renamed, kind)
      assert first.key != second.key
      assert mechanics.(first) == mechanics.(second), "mechanics changed for #{kind}"
    end

    # Orb types are fixed rule values. Exercise Lightning through its renamed channeling Card.
    [orb, change] = original.card.body.arguments
    [renamed_orb, renamed_change] = renamed.card.body.arguments
    assert Orbs.mechanics(orb) == Orbs.mechanics(renamed_orb)
    assert PowerChange.mechanics(change) == PowerChange.mechanics(renamed_change)

    # Events expose structured option rules through observe_option/1.
    assert original.event.key != renamed.event.key

    assert Enum.map(original.event.options, &RunEventDefinition.observe_option/1) ==
             Enum.map(renamed.event.options, &RunEventDefinition.observe_option/1)

    {combat, event} = contexts(original)
    {renamed_combat, renamed_event} = contexts(renamed)
    assert ModelObservation.observe(combat) == ModelObservation.observe(renamed_combat)
    assert ModelObservation.observe(event) == ModelObservation.observe(renamed_event)

    play = {:play, Action.play_card("card-copy")}
    {played, _} = Combat.step(combat, play)
    {renamed_played, _} = Combat.step(renamed_combat, play)
    model = ModelObservation.observe(played)
    assert model == ModelObservation.observe(renamed_played)
    assert model.state.actors["player"].orbs.multiplicities == %{lightning: 1}
    assert model.state.orb_rules.effects.lightning.evoke.amount.value == 2

    assert Enum.any?(model.state.powers["player"].multiplicities, fn {power, _count} ->
             power.source_kind == :power
           end)
  end

  defp definitions(prefix) do
    owner = Target.relative(:self)
    one = Quantity.literal(:count, 1)
    power = %{Powers.Distraction.definition() | key: prefix <> "-power"}
    orb = Orbs.new(:channel_orb, owner, :lightning, one)
    change = PowerChange.new(:apply_power, owner, power, one)

    %{
      card:
        Card.new(
          prefix <> "-card",
          Quantity.literal(:energy, 1),
          :skill,
          Program.sequence([orb, change])
        ),
      power: power,
      potion: %{Potions.BlockPotion.definition() | key: prefix <> "-potion"},
      relic: %{Relics.fetch!("BGRegal Pillow") | key: prefix <> "-relic"},
      enemy:
        EnemyDefinition.new(
          prefix <> "-enemy",
          8,
          Effect.gain_block(owner, Quantity.literal(:block, 2))
        ),
      reward: %EncounterReward{key: prefix <> "-reward", gold: 4, potion: true},
      event:
        RunEventDefinition.new(prefix <> "-event", [
          RunEventDefinition.option("take-gold", [RunEventDefinition.rule(:gain_gold, 2)])
        ])
    }
  end

  defp contexts(definitions) do
    player = "player"
    card = definitions.card
    catalog = Catalog.new([card], %{"card-copy" => card.key})

    state =
      State.new(%{player => Actor.new(:player, 8, 10, energy: 2, orb_board: :defect)})
      |> PotionInventory.put(player, PotionInventory.new([definitions.potion]))

    encounter = Encounter.new("encounter", [{definitions.enemy, 0}], reward: definitions.reward)

    combat_state =
      %{state | die: %Die{face: 2, initial: 2, locked: true}}
      |> State.put_zones(player, Zones.new(hand: ["card-copy"]))

    combat = Encounter.combat(encounter, combat_state, catalog, player, phase: :play, turn: 1)

    items =
      state |> RunItems.new(player, catalog, ["card-copy"]) |> RunItems.equip(definitions.relic)

    map = RunMap.new([%Room{key: "event-room", kind: :event, row: 0}], [], "event-room")
    run = Run.new(items, %{exordium: map})
    event = %RunEvent{definition: definitions.event}

    {combat, %{run | event: event, phase: :event, position: "event-room"}}
  end
end
