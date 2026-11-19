defmodule Spire.ShrugItOffTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Effect,
    Program,
    Quantity,
    Reactions,
    State,
    Trigger,
    Zones
  }

  alias Spire.Content.BoardGame.Cards.ShrugItOff

  test "16 catalog plays verify Block-before-draw, blocked draws and the official Block cap" do
    assert Spire.CatalogFixture.verify(ShrugItOff, "shrug_it_off") == 16
  end

  test "being at the Block cap does not stop the draw or invent a Block-gained trigger" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(ShrugItOff.definitions() ++ [idle], %{
        "copy" => "BGShrug It Off+",
        "drawn" => "idle"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1, block: 20),
        "e" => Actor.new(:enemy, 20, 20)
      })
      |> State.put_zones("p", Zones.new(hand: ["copy"], draw: ["drawn"]))
      |> Reactions.register(
        "block-ability",
        Trigger.new(
          :block_gained,
          Effect.gain_energy("p", Quantity.literal(:energy, 1))
        )
      )

    action = Action.play_card("copy")
    preview = CardPlay.preview(state, catalog, "p", action)
    assert preview.status == :requires_chance
    assert preview.observation.actors["p"].block == 20
    {next, _} = CardPlay.play(state, catalog, "p", action)
    assert State.zones!(next, "p").hand == ["drawn"]
    assert State.actor!(next, "p").energy == 0
    assert next.reactions.pending == []
  end
end
