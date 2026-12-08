defmodule Spire.BulletTimeTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Combat,
    Die,
    Program,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.BulletTime

  test "16 catalog plays compare cost, draw lock, physical-copy free grants and cleanup" do
    assert Spire.CatalogFixture.verify(BulletTime, "bullet_time") == 16
    for c <- BulletTime.definitions(), do: assert(Cards.fetch!(c.key) == c)
  end

  test "current-hand Backflip is free but cannot draw; later Exhume recovery gets no discount" do
    for {c, energy} <- [{BulletTime.base(), 3}, {BulletTime.upgraded(), 2}] do
      catalog =
        Catalog.new(Cards.definitions(), %{
          "bullet" => c.key,
          "flip" => "BGBackflip+",
          "exhume" => "BGExhume+",
          "collect" => "BGCollect",
          "hidden" => "BGStrike_R"
        })

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: energy),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones(
          "p",
          Zones.new(hand: ["bullet", "flip", "exhume"], draw: ["hidden"], exhaust: ["collect"])
        )

      {ready, _} = CardPlay.play(initial, catalog, "p", Action.play_card("bullet"))
      assert State.actor!(ready, "p").energy == 0
      assert State.zones!(ready, "p").free_grants == ["exhume", "flip"]
      assert State.zones!(ready, "p").draw_blocked
      {blocked, trace} = CardPlay.play(ready, catalog, "p", Action.play_card("flip"))
      assert State.zones!(blocked, "p").draw == ["hidden"]
      assert State.zones!(blocked, "p").hand == ["exhume"]
      assert State.actor!(blocked, "p").block == 2

      assert CardPlay.preview(ready, catalog, "p", Action.play_card("flip")) == %{
               observation: State.observe(blocked),
               trace: trace
             }

      {waiting, _} = CardPlay.play(blocked, catalog, "p", Action.play_card("exhume"))
      assert Choices.available(waiting) == [["collect"]]

      {done, _} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), ["collect"],
          combat: true
        )

      assert State.zones!(done, "p").hand == ["collect"]
      assert State.zones!(done, "p").free_grants == []
      refute Action.play_card("collect") in CardPlay.legal_actions(done, catalog, "p")
    end
  end

  test "next turn restores drawing and retained cards recover their normal cost" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "bullet" => "BGBulletTime",
        "protect" => "BGProtect",
        "drawn" => "BGStrike_R"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones(
        "p",
        Zones.new(hand: ["bullet", "protect"], draw: ["drawn"], known_top: ["drawn"])
      )

    initial = %{initial | die: %Die{initial: 3, face: 3, locked: true}}

    combat =
      Combat.new(initial, catalog, "p", ["e"], %{"e" => Program.sequence([])},
        phase: :play,
        turn: 1,
        hand_size: 1
      )

    {ready, _} = Combat.step(combat, {:play, Action.play_card("bullet")})
    assert State.zones!(ready.state, "p").free_grants == ["protect"]
    {next, _} = Combat.step(ready, :end_turn)
    assert next.turn == 2
    assert State.zones!(next.state, "p").hand == ["protect", "drawn"]
    refute State.zones!(next.state, "p").draw_blocked
    assert State.zones!(next.state, "p").free_grants == []
    {done, _} = Combat.step(next, {:play, Action.play_card("protect")})
    assert State.actor!(done.state, "p").energy == 1
    assert Codec.decode_combat(Codec.encode_combat(done)) == done
  end
end
