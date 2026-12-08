defmodule Spire.ClotheslineTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Combat, Program, Quantity, State, Zones}
  alias Spire.Content.BoardGame.Cards.Clothesline
  @fixtures __DIR__ |> Path.join("fixtures/clothesline.json") |> File.read!() |> :json.decode()
  test "288 Python plays compare damage, later Weak, existing token stacks and caps" do
    assert Spire.CatalogFixture.verify(Clothesline, "clothesline") == 288
  end

  test "Weak reduces each hit of the next real enemy action and is consumed once" do
    for c <- Clothesline.definitions() do
      catalog = Catalog.new(Clothesline.definitions(), %{"copy" => c.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 20, 20)})
        |> State.put_zones("p", Zones.new(hand: ["copy"]))

      enemy =
        Program.hits("e", ["p"], [Quantity.literal(:damage, 3)], Quantity.literal(:count, 2))

      combat = Combat.new(state, catalog, "p", ["e"], %{"e" => enemy}, hand_size: 1)
      {combat, _} = Combat.start(combat)
      {combat, _} = Combat.step(combat, {:play, Action.play_card("copy", "e")})
      assert State.actor!(combat.state, "e").weak == 1
      {next, _} = Combat.step(combat, :end_turn)
      assert State.actor!(next.state, "p").hp == 6
      assert State.actor!(next.state, "e").weak == 0
    end
  end

  test "a defeated target gains no Weak, with or without another enemy alive" do
    for c <- Clothesline.definitions(), other <- [false, true] do
      catalog = Catalog.new(Clothesline.definitions(), %{"copy" => c.key})

      actors = %{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 1, 10, weak: 2)
      }

      actors = if other, do: Map.put(actors, "other", Actor.new(:enemy, 10, 10)), else: actors
      state = State.new(actors) |> State.put_zones("p", Zones.new(hand: ["copy"]))
      {next, _} = CardPlay.play(state, catalog, "p", Action.play_card("copy", "e"))
      assert State.actor!(next, "e").weak == 0
      assert State.zones!(next, "p").discard == ["copy"]
      raw = Enum.find(@fixtures["terminal_examples"], &(&1["key"] == c.key))
      assert raw["python_weak"] == 1
    end
  end
end
