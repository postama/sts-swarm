defmodule Spire.MiracleCardsTest do
  use ExUnit.Case, async: true
  alias Spire.{Action, Actor, CardPlay, Catalog, Codec, Reactions, State, Zones}
  alias Spire.Content.BoardGame.Cards

  alias Spire.Content.BoardGame.Cards.{
    Prostrate,
    Pray,
    Collect,
    DeusExMachina,
    Worship,
    Brilliance
  }

  test "six actual card pairs match 2544 token, payment, cap and draw scenarios" do
    for {module, name, count} <- [
          {Prostrate, "prostrate", 176},
          {Pray, "pray", 176},
          {Collect, "collect", 176},
          {DeusExMachina, "deus_ex_machina", 192},
          {Worship, "worship", 1120},
          {Brilliance, "brilliance", 704}
        ] do
      assert Spire.CatalogFixture.verify(module, name) == count
      for c <- module.definitions(), do: assert(Cards.fetch!(c.key) == c)
    end
  end

  test "Brilliance counts post-payment Miracles and keeps zero-hit Attack token cleanup" do
    for c <- Brilliance.definitions(), tokens <- [1, 3], energy <- [0, 1] do
      catalog = Catalog.new(Brilliance.definitions(), %{"c" => c.key})

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: energy, miracles: tokens, weak: 1),
          "e" => Actor.new(:enemy, 100, 100, vulnerable: 1)
        })
        |> State.put_zones("p", Zones.new(hand: ["c"]))

      {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("c", "e"))
      remaining = tokens - if(energy == 0, do: 1, else: 0)
      hits = Enum.filter(trace, &(&1.op == :hit))
      assert length(hits) == remaining
      assert State.actor!(done, "p").miracles == remaining
      assert State.actor!(done, "p").weak == 0
      assert State.actor!(done, "e").vulnerable == 0

      assert State.actor!(done, "e").hp ==
               100 - remaining * if(c.key == "BGBrilliance", do: 2, else: 3)
    end
  end

  test "Pray finishes its draw lock before deferred abilities can draw again" do
    for c <- Pray.definitions() do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "pray" => c.key,
          "dark" => "BGDark Embrace",
          "collect" => "BGCollect",
          "draw-a" => "BGStrike_R",
          "draw-b" => "BGStrike_G",
          "draw-c" => "BGStrike_W"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones(
          "p",
          Zones.new(
            hand: ["dark", "pray", "collect"],
            draw: ["draw-a", "draw-b", "draw-c"],
            known_top: ["draw-c", "draw-b", "draw-a"]
          )
        )

      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("dark"))
      {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("pray"))
      assert State.zones!(state, "p").draw_blocked
      assert State.zones!(state, "p").hand == ["collect", "draw-c", "draw-b"]
      {queued, _} = CardPlay.play(state, catalog, "p", Action.play_card("collect"))
      [id] = Reactions.available(queued)
      {done, _} = Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id)
      assert State.zones!(done, "p").hand == ["draw-c", "draw-b"]
      assert State.zones!(done, "p").draw == ["draw-a"]
    end
  end

  test "Worship's captured X is paid with tokens before gaining X plus one" do
    for c <- Worship.definitions() do
      catalog = Catalog.new(Worship.definitions(), %{"w" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 6, miracles: 5),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["w"]))

      action = Action.play_card("w", nil, 11)
      {done, _} = CardPlay.play(initial, catalog, "p", action)
      assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} == {0, 5}
      assert State.zones!(done, "p").exhaust == ["w"]
      assert c.retain == String.ends_with?(c.key, "+")
      assert Codec.decode_card(Codec.encode_card(c)) == c
    end
  end
end
