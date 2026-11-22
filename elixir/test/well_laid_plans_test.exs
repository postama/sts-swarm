defmodule Spire.WellLaidPlansTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, Catalog, Codec, Combat, Die, Program, State, Zones}
  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual source plays and Retain capacity fixtures verify both variants" do
    assert Spire.CatalogFixture.verify(Cards.WellLaidPlans, "well_laid_plans_card") == 16

    assert Spire.RetentionChoiceFixture.verify(
             Powers.RetainCard.definition(),
             "well_laid_plans_power"
           ) == 48

    assert Powers.fetch!("RetainCard") == Powers.RetainCard.definition()
    for card <- Cards.WellLaidPlans.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  defp finish_discard(combat) do
    case Combat.legal_actions(combat) do
      [{:discard, _} = action | _] ->
        {next, _} = Combat.step(combat, action)
        finish_discard(next)

      [{:reaction, _} = action | _] when combat.phase == :discard ->
        {next, _} = Combat.step(combat, action)
        finish_discard(next)

      _ ->
        combat
    end
  end

  defp choose_retained(combat, selected) do
    {ending, _} = Combat.step(combat, :end_turn)
    id = Enum.find(ending.state.reactions.pending, &String.starts_with?(&1.trigger, "@power/")).id
    {waiting, _} = Combat.step(ending, {:reaction, id})
    assert waiting.state.pending_choice != nil

    {next, _} =
      Combat.step(Codec.decode_combat(Codec.encode_combat(waiting)), {:choose_cards, selected})

    finish_discard(next)
  end

  test "physical base and upgraded copies combine capacity and previous-round memory remains eligible" do
    idle = Card.new("idle", Spire.Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    innate =
      Card.new("innate", Spire.Quantity.literal(:energy, 0), :skill, Program.sequence([]),
        retain: true
      )

    catalog =
      Catalog.new(Cards.WellLaidPlans.definitions() ++ [idle, innate], %{
        "power-a" => "BGWellLaidPlans",
        "power-b" => "BGWellLaidPlans+",
        "a" => "idle",
        "b" => "idle",
        "innate" => "innate"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["power-a", "power-b", "a", "b", "innate"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("power-a")})
    {combat, _} = Combat.step(combat, {:play, Action.play_card("power-b")})
    assert combat.state.powers["p"]["RetainCard"].stacks == 3
    ready = choose_retained(combat, ["a", "b"])
    assert ready.phase == :play
    assert ready.turn == 2
    assert State.zones!(ready.state, "p").hand == ["a", "b", "innate"]
    assert State.zones!(ready.state, "p").retained == ["a", "b", "innate"]
    again = choose_retained(ready, ["a", "b"])
    assert again.turn == 3
    assert State.zones!(again.state, "p").hand == ["a", "b", "innate"]
    assert State.zones!(again.state, "p").powers == ["power-a", "power-b"]
  end

  test "a chosen Ethereal copy survives once, then Exhausts if retention is declined next round" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "power" => "BGWellLaidPlans",
        "ghost" => Cards.GhostlyArmor.base().key
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["power", "ghost"]))
      |> Map.put(:die, %Die{initial: 3, face: 3, locked: true})

    combat =
      Combat.new(state, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {combat, _} = Combat.step(combat, {:play, Action.play_card("power")})
    ready = choose_retained(combat, ["ghost"])
    assert State.zones!(ready.state, "p").hand == ["ghost"]
    assert State.zones!(ready.state, "p").exhaust == []
    done = choose_retained(ready, [])
    assert done.phase == :play
    assert State.zones!(done.state, "p").hand == []
    assert State.zones!(done.state, "p").exhaust == ["ghost"]
  end
end
