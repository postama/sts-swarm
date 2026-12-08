defmodule Spire.FlashOfSteelTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, Card, CardPlay, Catalog, Program, Quantity, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.FlashOfSteel
  @fixtures __DIR__ |> Path.join("fixtures/flash_of_steel.json") |> File.read!() |> :json.decode()
  test "96 Python plays compare hit modifiers, printed draw and upgrade-only Exhaust removal" do
    assert Spire.CatalogFixture.verify(FlashOfSteel, "flash_of_steel") == 96
  end

  test "lethal hits skip the printed draw and do not queue Dark Embrace; live targets preserve both stages" do
    idle = Card.new("idle", Quantity.literal(:energy, 0), :skill, Program.sequence([]))

    for c <- FlashOfSteel.definitions(), hp <- [1, 2] do
      catalog =
        Catalog.new(Cards.definitions() ++ [idle], %{
          "dark" => "BGDark Embrace",
          "copy" => c.key,
          "a" => "idle",
          "b" => "idle"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, hp, 20)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["dark", "copy"], draw: ["a", "b"], known_top: ["b", "a"])
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {next, trace} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(next, "p").energy == 0

      assert CardPlay.preview(state, catalog, "p", Action.play_card("copy", "e")) == %{
               observation: State.observe(next),
               trace: trace
             }

      if hp == 1 do
        assert State.outcome(next) == :won
        assert State.zones!(next, "p").hand == []
        assert State.zones!(next, "p").draw == ["a", "b"]
        assert Reactions.available(next) == []
        raw = Enum.find(@fixtures["terminal_examples"], &(&1["key"] == c.key))
        assert raw["python_hand"] == ["hidden"]
      else
        assert State.zones!(next, "p").hand == ["b"]

        if c.destination == :exhaust do
          [id] = Reactions.available(next)
          {done, _} = Reactions.resolve(next, id)
          assert State.zones!(done, "p").hand == ["b", "a"]
        else
          assert Reactions.available(next) == []
        end
      end

      if c.destination == :exhaust,
        do: assert(State.zones!(next, "p").exhaust == ["copy"]),
        else: assert(State.zones!(next, "p").discard == ["copy"])
    end
  end
end
