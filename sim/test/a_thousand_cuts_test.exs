defmodule Spire.AThousandCutsTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    EnemyLayout,
    Program,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}
  alias Spire.Content.BoardGame.Cards.AThousandCuts

  test "36 callback scenarios compare every row/Boss target and independent ordinary damage" do
    power = Powers.AThousandCuts.definition()
    assert Powers.fetch!(power.key) == power
    assert Spire.RowPowerFixture.verify(power, "a_thousand_cuts_power", :draw_pile_shuffled) == 36
  end

  test "16 base/upgrade plays verify cost, inactive application and physical Power persistence" do
    assert Spire.CatalogFixture.verify(AThousandCuts, "a_thousand_cuts_card") == 16
    for c <- AThousandCuts.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "a reshuffling Battle Trance finishes draws and draw lock before combined Power damage" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    catalog =
      Catalog.new(Cards.definitions() ++ [idle], %{
        "base" => "BGAThousandCuts",
        "up" => "BGAThousandCuts+",
        "trance" => "BGBattle Trance",
        "a" => "idle",
        "b" => "idle"
      })

    actors =
      Map.new(0..3, &{"e#{&1}", Actor.new(:enemy, 100, 100, block: 3, vulnerable: 1)})
      |> Map.put("p", Actor.new(:player, 10, 10, energy: 6, strength: 8, weak: 1))

    initial =
      State.new(actors)
      |> State.put_zones("p", Zones.new(hand: ["base", "up", "trance"], discard: ["a", "b"]))
      |> EnemyLayout.put_row("e2", 1)
      |> EnemyLayout.put_row("e3", 1)
      |> EnemyLayout.put_boss("e3")

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("base"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    preview = CardPlay.preview(state, catalog, "p", Action.play_card("trance"))
    assert preview.status == :requires_chance
    assert preview.observation.zones["p"].hand == []
    {queued, trace} = CardPlay.play(state, catalog, "p", Action.play_card("trance"))
    assert Enum.find(trace, &(&1.op == :draw)).reshuffles == 1
    assert Enum.sort(State.zones!(queued, "p").hand) == ["a", "b"]
    assert State.zones!(queued, "p").draw_blocked
    assert State.zones!(queued, "p").discard == ["trance"]
    assert State.actor!(queued, "e0").hp == 100
    [id] = Reactions.available(queued)

    {waiting, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id,
        combat: true,
        catalog: catalog
      )

    assert Choices.available(waiting) == ["e0", "e2"]
    {done, _} = Choices.resolve(waiting, "e0", combat: true)
    assert Enum.map(0..3, &State.actor!(done, "e#{&1}").hp) == [91, 91, 100, 91]
    assert State.actor!(done, "p").weak == 1
    assert State.actor!(done, "e0").vulnerable == 1
    assert State.zones!(done, "p").powers == ["base", "up"]
    assert done.powers["p"]["BoardGame:BGAThousandCutsPower"].stacks == 12
    assert Reactions.available(done) == []
  end
end
