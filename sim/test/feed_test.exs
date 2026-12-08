defmodule Spire.FeedTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Card,
    CardPlay,
    Catalog,
    Codec,
    Effect,
    Poison,
    Program,
    Quantity,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards

  test "1536 source scenarios verify both variants and the clarified reward for summoned enemies" do
    assert Spire.DefeatBonusFixture.verify("feed", Cards.Feed) == 1536

    for card <- Cards.Feed.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Card.mechanics(%{card | key: "unfamiliar"}) == Card.mechanics(card)
    end
  end

  test "summoned enemies qualify and the fixture retains Python's differing exclusion" do
    examples =
      __DIR__
      |> Path.join("fixtures/feed.json")
      |> File.read!()
      |> :json.decode()
      |> Map.fetch!("cases")

    for {key, gain} <- [{"BGFeed", 1}, {"BGFeed+", 2}] do
      assert Enum.any?(examples, fn example ->
               example["key"] == key and example["minion"] and example["after"]["hp"] == 0 and
                 example["python_after"]["strength"] == 0 and example["after"]["strength"] == gain
             end)
    end

    card = Cards.Feed.upgraded()
    catalog = Catalog.new(Cards.Feed.definitions(), %{"f" => card.key})

    state =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 1),
        "summon" => Actor.new(:enemy, 3, 3)
      })
      |> State.put_zones("p", Zones.new(hand: ["f"]))

    {done, _} = CardPlay.play(state, catalog, "p", Action.play_card("f", "summon"))
    assert State.actor!(done, "p").strength == 2
    assert State.zones!(done, "p").exhaust == ["f"]
  end

  test "the gained Strength modifies a following physical Attack and Feed Exhausts only itself" do
    for {card, strength} <- [{Cards.Feed.base(), 1}, {Cards.Feed.upgraded(), 2}] do
      catalog =
        Catalog.new(Cards.Feed.definitions() ++ Cards.StrikeRed.definitions(), %{
          "f" => card.key,
          "s" => "BGStrike_R"
        })

      state =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3),
          "a" => Actor.new(:enemy, 3, 3),
          "b" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["f", "s"]))

      {fed, _} = CardPlay.play(state, catalog, "p", Action.play_card("f", "a"))
      assert State.actor!(fed, "p").strength == strength
      assert State.zones!(fed, "p").exhaust == ["f"]

      {done, _} =
        CardPlay.play(
          Codec.decode_state(Codec.encode_state(fed)),
          catalog,
          "p",
          Action.play_card("s", "b")
        )

      assert State.actor!(done, "b").hp == 99 - strength
      assert State.zones!(done, "p").discard == ["s"]
      assert State.zones!(done, "p").exhaust == ["f"]
      assert TurnStats.get(done, "p").attacks_played == 2
    end
  end

  test "a later Poison death does not retrospectively qualify Feed's earlier nonlethal hit" do
    card = Cards.Feed.base()
    catalog = Catalog.new(Cards.Feed.definitions(), %{"f" => card.key})

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 4, 4)})
      |> State.put_zones("p", Zones.new(hand: ["f"]))

    {state, _} = Program.run(state, Effect.apply_poison("e", Quantity.literal(:poison, 1)))
    {fed, _} = CardPlay.play(state, catalog, "p", Action.play_card("f", "e"))
    assert State.actor!(fed, "e").hp == 1
    assert State.actor!(fed, "p").strength == 0
    {done, _} = Poison.resolve(fed)
    assert State.actor!(done, "e").hp == 0
    assert State.actor!(done, "p").strength == 0
  end

  test "Havoc's free Feed awards the killing-hit bonus before both nested physical cleanups" do
    catalog =
      Catalog.new(Cards.Havoc.definitions() ++ Cards.Feed.definitions(), %{
        "h" => "BGHavoc",
        "f" => "BGFeed+"
      })

    state =
      State.new(%{"p" => Actor.new(:player, 10, 10, energy: 1), "e" => Actor.new(:enemy, 3, 3)})
      |> State.put_zones("p", Zones.new(hand: ["h"], draw: ["f"], known_top: ["f"]))

    {done, trace} = CardPlay.play(state, catalog, "p", Action.play_card("h"))
    assert State.outcome(done) == :won
    assert State.actor!(done, "p").strength == 2
    assert State.actor!(done, "p").energy == 0
    assert State.zones!(done, "p").exhaust == ["f"]
    assert State.zones!(done, "p").discard == ["h"]
    assert State.zones!(done, "p").playing == []
    assert TurnStats.get(done, "p").cards_played == 2

    assert CardPlay.preview(state, catalog, "p", Action.play_card("h")) == %{
             observation: State.observe(done),
             trace: trace
           }
  end
end
