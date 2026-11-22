defmodule Spire.WishTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    Autoplay,
    Card,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    Program,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.Cards
  alias Spire.Content.BoardGame.Cards.{Wish, BecomeAlmighty, LiveForever, FameAndFortune}

  test "96 source scenarios compare all alternatives, payments, caps, manual surplus and parent cleanup" do
    assert Spire.CardOptionFixture.verify(Wish, "wish") == 96

    for module <- [Wish, BecomeAlmighty, LiveForever, FameAndFortune],
        c <- module.definitions() do
      assert Cards.fetch!(c.key) == c
      assert Codec.decode_card(Codec.encode_card(c)) == c
      assert Card.mechanics(%{c | key: "renamed"}) == Card.mechanics(c)
    end
  end

  test "option definitions are unplayable and cannot create independent Skill or Power plays" do
    for module <- [BecomeAlmighty, LiveForever, FameAndFortune], c <- module.definitions() do
      catalog = Catalog.new(module.definitions(), %{"option" => c.key})

      state =
        State.new(%{"p" => Actor.new(:player, 10, 10), "e" => Actor.new(:enemy, 100, 100)})
        |> State.put_zones("p", Zones.new(hand: ["option"]))

      assert CardPlay.legal_actions(state, catalog, "p") == []

      {done, _} =
        Program.run(state, Autoplay.new("p", "option", :hand), catalog: catalog, combat: true)

      assert {State.actor!(done, "p").strength, State.actor!(done, "p").block,
              State.actor!(done, "p").miracles} == {0, 0, 0}

      assert TurnStats.get(done, "p").cards_played == 0
    end
  end

  test "free Wish keeps no manual surplus conversion and still Exhausts only the parent" do
    for c <- Wish.definitions() do
      catalog = Catalog.new(Wish.definitions(), %{"wish" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, miracles: 5),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["wish"]))

      {waiting, _} =
        Program.run(initial, Autoplay.new("p", "wish", :hand), catalog: catalog, combat: true)

      assert Choices.available(waiting) == [0, 1, 2]
      assert State.zones!(waiting, "p").playing == ["wish"]

      {done, trace} =
        Choices.resolve(Codec.decode_state(Codec.encode_state(waiting)), 2, combat: true)

      assert {State.actor!(done, "p").energy, State.actor!(done, "p").miracles} == {0, 5}
      assert State.zones!(done, "p").exhaust == ["wish"]
      assert TurnStats.get(done, "p").cards_played == 1
      assert TurnStats.get(done, "p").skills_played == 1

      assert Choices.preview(waiting, 2, combat: true) == %{
               observation: State.observe(done),
               trace: trace
             }
    end
  end

  test "selected Block and parent Exhaust queue Juggernaut and Feel No Pain only after option resolution" do
    catalog =
      Catalog.new(Cards.definitions(), %{
        "juggernaut" => "BGJuggernaut",
        "feel" => "BGFeel No Pain",
        "wish" => "BGWish"
      })

    initial =
      State.new(%{
        "p" => Actor.new(:player, 10, 10, energy: 6),
        "e" => Actor.new(:enemy, 100, 100)
      })
      |> State.put_zones("p", Zones.new(hand: ["juggernaut", "feel", "wish"]))

    {state, _} = CardPlay.play(initial, catalog, "p", Action.play_card("juggernaut"))
    {state, _} = CardPlay.play(state, catalog, "p", Action.play_card("feel"))
    {waiting, _} = CardPlay.play(state, catalog, "p", Action.play_card("wish"))
    assert State.zones!(waiting, "p").exhaust == []
    assert waiting.reactions.pending == []
    {queued, _} = Choices.resolve(waiting, 1, combat: true)
    assert State.actor!(queued, "p").block == 10
    assert State.zones!(queued, "p").exhaust == ["wish"]
    assert length(queued.reactions.pending) == 2
    [first] = Reactions.available(queued)
    {targeting, _} = Reactions.resolve(queued, first, combat: true, catalog: catalog)
    {after_first, _} = Choices.resolve(targeting, "e", combat: true)
    [feel] = Reactions.available(after_first)
    {blocked, _} = Reactions.resolve(after_first, feel, combat: true)
    assert State.actor!(blocked, "p").block == 11
    [second] = Reactions.available(blocked)
    {targeting, _} = Reactions.resolve(blocked, second, combat: true)
    {done, _} = Choices.resolve(targeting, "e", combat: true)
    assert State.actor!(done, "e").hp == 98
    assert TurnStats.get(done, "p").cards_played == 3
    assert State.zones!(done, "p").powers == ["juggernaut", "feel"]
  end

  test "Strength alternative gains only the remaining room below eight" do
    for c <- Wish.definitions(), strength <- [7, 8] do
      catalog = Catalog.new(Wish.definitions(), %{"wish" => c.key})

      initial =
        State.new(%{
          "p" => Actor.new(:player, 10, 10, energy: 3, strength: strength),
          "e" => Actor.new(:enemy, 100, 100)
        })
        |> State.put_zones("p", Zones.new(hand: ["wish"]))

      {waiting, _} = CardPlay.play(initial, catalog, "p", Action.play_card("wish"))
      {done, trace} = Choices.resolve(waiting, 0, combat: true)
      assert State.actor!(done, "p").strength == 8
      assert Enum.find(trace, &(&1.op == :gain_strength)).change == 8 - strength
      assert State.actor!(done, "p").energy == 0
      assert State.zones!(done, "p").exhaust == ["wish"]
    end
  end
end
