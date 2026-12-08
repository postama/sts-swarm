defmodule Spire.ComposedResourceBatchTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    EnemyLayout,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{Anger, Setup, Panacea, PiercingWail, Vault}

  test "shared fixtures cover all five base/upgrade pairs" do
    assert Spire.CatalogFixture.verify(Anger, "anger") == 96
    assert Spire.CatalogFixture.verify(Setup, "setup") == 48
    assert Spire.CatalogFixture.verify(Panacea, "panacea") == 144
    assert Spire.RowCardFixture.verify(PiercingWail, "piercing_wail") == 576
    assert Spire.BulkHandCardFixture.verify(Vault, "vault") == 192

    for m <- [Anger, Setup, Panacea, PiercingWail, Vault],
        c <- m.definitions(),
        do: assert(Cards.fetch!(c.key) == c)
  end

  test "Anger returns the same copy to a known top, allowing exact Pommel Strike redraw" do
    for c <- Anger.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "anger" => c.key,
          "pommel" => "BGPommel Strike",
          "hidden" => "BGStrike_R"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 2),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["anger", "pommel"], draw: ["hidden"]))

      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("anger", "e"))
      assert State.zones!(ready, "p").known_top == ["anger"]
      {done, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("pommel", "e"))
      assert State.zones!(done, "p").hand == ["anger"]
      assert State.zones!(done, "p").draw == ["hidden"]
      assert State.zones!(done, "p").discard == ["pommel"]

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("pommel", "e")) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "Piercing Wail gains capped Block before selecting one row and Boss for Weak" do
    for c <- PiercingWail.definitions() do
      catalog = Catalog.new(PiercingWail.definitions(), %{"wail" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 1, block: 19),
          "e0" => Actor.new(:enemy, 100, 100, weak: 2),
          "e1" => Actor.new(:enemy, 100, 100),
          "boss" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["wail"]))
        |> EnemyLayout.put_row("e1", 1)
        |> EnemyLayout.put_row("boss", 1)
        |> EnemyLayout.put_boss("boss")

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("wail"))
      assert State.actor!(waiting, "p").block == 20
      assert State.actor!(waiting, "e0").weak == 2
      {done, _} = Choices.resolve(waiting, "e0", combat: true)

      assert {State.actor!(done, "e0").weak, State.actor!(done, "e1").weak,
              State.actor!(done, "boss").weak} == {3, 0, 1}

      assert State.zones!(done, "p").exhaust == ["wail"]
    end
  end

  test "Vault completes its draw and Energy before Reflex and After Image; Retain traits control discard" do
    copies =
      Map.new(1..7, &{"draw-#{&1}", "BGStrike_R"})
      |> Map.merge(%{
        "image" => "BGAfterImage",
        "vault" => "BGVault",
        "keep" => "BGProtect",
        "reflex" => "BGReflex",
        "loose" => "BGDefend_R"
      })

    catalog = Catalog.new(Cards.definitions(), copies)
    draw = Enum.map(1..7, &"draw-#{&1}")

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(
          hand: ["image", "vault", "keep", "reflex", "loose"],
          draw: draw,
          known_top: Enum.reverse(draw),
          retained: ["loose"]
        )
      )

    {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("image"))
    {queued, _} = CardPlay.play(ready, catalog, "p", Action.play_card("vault"))
    assert State.actor!(queued, "p").energy == 5

    assert State.zones!(queued, "p").hand == [
             "keep",
             "draw-7",
             "draw-6",
             "draw-5",
             "draw-4",
             "draw-3"
           ]

    assert State.zones!(queued, "p").exhaust == ["vault"]
    assert State.zones!(queued, "p").retained == []
    assert length(Reactions.available(queued)) == 2

    done =
      Enum.reduce(1..2, queued, fn _, state ->
        [id | _] = Reactions.available(state)
        elem(Reactions.resolve(state, id, catalog: catalog), 0)
      end)

    assert State.zones!(done, "p").hand == [
             "keep",
             "draw-7",
             "draw-6",
             "draw-5",
             "draw-4",
             "draw-3",
             "draw-2",
             "draw-1"
           ]

    assert State.actor!(done, "p").block == 1
  end
end
