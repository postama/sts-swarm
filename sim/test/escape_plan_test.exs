defmodule Spire.EscapePlanTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, State, Zones}
  alias Spire.Content.BoardGame.Cards

  test "480 actual base and upgraded source plays verify draw-dependent versus unconditional Block" do
    assert Spire.DrawBranchFixture.verify(Cards.EscapePlan.definitions(), "escape_plan") == 480
    for card <- Cards.EscapePlan.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "mandatory Void callback follows the upgrade's Block and never satisfies the base Skill check" do
    for card <- Cards.EscapePlan.definitions() do
      catalog = Catalog.new(Cards.definitions(), %{"c" => card.key, "void" => "BGVoidCard"})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"], draw: ["void"], known_top: ["void"]))

      {done, trace} = CardPlay.play(initial, catalog, "p", Action.play_card("c"))
      upgraded = card.key == "BGEscapePlan+"
      assert State.actor!(done, "p").block == if(upgraded, do: 1, else: 0)
      assert State.actor!(done, "p").hp == 10
      assert State.actor!(done, "p").energy == 0

      if upgraded do
        assert Enum.find_index(trace, &(&1.op == :gain_block)) <
                 Enum.find_index(trace, &(&1.op == :draw))
      end

      assert State.zones!(done, "p").supply == ["void"]
      assert State.zones!(done, "p").discard == ["c"]

      assert CardPlay.preview(initial, catalog, "p", Action.play_card("c")) == %{
               observation: State.observe(done),
               trace: trace
             }

      assert Codec.decode_state(Codec.encode_state(done)) == done
    end
  end
end
