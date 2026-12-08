defmodule Spire.DevotionTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Codec,
    Event,
    Quantity,
    Reactions,
    State,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  test "actual source plays and repeated timed callbacks preserve caps, draws and expiry" do
    assert Spire.TimedCardFixture.verify(Cards.Devotion, "devotion") == 24
    assert Powers.fetch!("BGDevotionPower") == Powers.Devotion.definition()
    for card <- Cards.Devotion.definitions(), do: assert(Cards.fetch!(card.key) == card)
  end

  test "final callback finishes both printed effects before Exhaust and deferred abilities" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "c" => "BGDevotion",
        "fnp" => "BGFeel No Pain",
        "draw" => "BGStrike_R"
      })

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 3, miracles: 4),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["c", "fnp"], draw: ["draw"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("fnp"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("c"))

    final =
      Enum.reduce(1..3, state, fn tick, current ->
        queued =
          Reactions.record(current, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

        [id] = Reactions.available(queued)

        {next, _} =
          Reactions.resolve(Codec.decode_state(Codec.encode_state(queued)), id, catalog: catalog)

        assert State.actor!(next, "p").miracles == 5
        assert State.actor!(next, "p").energy == 1
        assert State.zones!(next, "p").hand == ["draw"]
        assert State.zones!(next, "p").exhaust == if(tick == 3, do: ["c"], else: [])
        assert length(Reactions.available(next)) == if(tick == 3, do: 1, else: 0)
        next
      end)

    assert State.zones!(final, "p").powers == ["fnp"]
    assert State.actor!(final, "p").block == 0
    [id] = Reactions.available(final)
    {done, _} = Reactions.resolve(final, id)
    assert State.actor!(done, "p").block == 1
    assert done.reactions.one_shots == []
  end

  test "base and upgrade retain their separate physical durations" do
    catalog =
      Catalog.new(Cards.Devotion.definitions(), %{"a" => "BGDevotion", "b" => "BGDevotion+"})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 2),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["a", "b"]))

    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("a"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("b"))

    final =
      Enum.reduce(1..4, state, fn tick, current ->
        queued =
          Reactions.record(current, Event.new(:turn_start, "p", Quantity.literal(:count, 1)))

        next =
          Enum.reduce(Enum.reverse(Reactions.available(queued)), queued, fn id, acc ->
            elem(Reactions.resolve(acc, id, catalog: catalog), 0)
          end)

        expected =
          case tick do
            n when n < 3 -> []
            3 -> ["a"]
            4 -> ["a", "b"]
          end

        assert State.zones!(next, "p").exhaust == expected

        next
      end)

    assert final.reactions.one_shots == []
    assert State.zones!(final, "p").powers == []
    assert State.actor!(final, "p").miracles == 5
  end
end
