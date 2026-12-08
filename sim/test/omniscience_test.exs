defmodule Spire.OmniscienceTest do
  use ExUnit.Case, async: true

  alias Spire.{
    Action,
    Actor,
    CardPlay,
    Catalog,
    Choices,
    Codec,
    PowerChange,
    Quantity,
    Reactions,
    State,
    TurnStats,
    Zones
  }

  alias Spire.Content.BoardGame.{Cards, Powers}

  defp build(hand, draw, copies, options \\ []) do
    catalog =
      Catalog.new(
        Cards.definitions(),
        Map.merge(%{"omni" => "BGOmniscience", "up" => "BGOmniscience+"}, copies)
      )

    actors = %{"p" => Actor.new(:player, 10, 10, energy: 6), "e" => Actor.new(:enemy, 100, 100)}

    actors =
      if Keyword.get(options, :multiple, false),
        do: Map.put(actors, "other", Actor.new(:enemy, 100, 100)),
        else: actors

    state =
      State.new(actors, Keyword.get(options, :seed, 0))
      |> State.put_zones(
        "p",
        Zones.new(
          hand: hand,
          draw: draw,
          known_top: if(Keyword.get(options, :known, false), do: Enum.reverse(draw), else: [])
        )
      )

    {state, catalog}
  end

  defp choose(state, selected),
    do: Choices.resolve(Codec.decode_state(Codec.encode_state(state)), selected, combat: true)

  test "432 actual parent plays verify both costs, search, free copies, Exhaust and final shuffle" do
    assert Spire.SearchPlayFixture.verify("omniscience", Cards.Omniscience) == 432

    for card <- Cards.Omniscience.definitions() do
      assert Cards.fetch!(card.key) == card
      assert Codec.decode_card(Codec.encode_card(card)) == card
      assert Spire.Card.mechanics(%{card | key: "unfamiliar"}) == Spire.Card.mechanics(card)
    end
  end

  test "search and independent enemy targets keep the parent and physical original outside discard" do
    {state, catalog} =
      build(["omni"], ["hit", "block"], %{"hit" => "BGStrike_W", "block" => "BGDefend_W"},
        multiple: true
      )

    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("omni"))
    assert Choices.available(searching) == [["block"], ["hit"]]
    assert State.zones!(searching, "p").known_draw == ["block", "hit"]
    assert State.zones!(searching, "p").known_top == []
    assert State.zones!(searching, "p").playing == ["omni"]
    {targeting, _} = choose(searching, ["hit"])
    assert State.zones!(targeting, "p").playing == ["omni", "hit"]
    assert Choices.available(targeting) == ["e", "other"]
    {copy_target, _} = choose(targeting, "e")
    assert Choices.available(copy_target) == ["e", "other"]
    {done, _} = choose(copy_target, "other")
    assert State.actor!(done, "e").hp == 99
    assert State.actor!(done, "other").hp == 99
    assert State.actor!(done, "p").energy == 3
    assert State.zones!(done, "p").exhaust == ["hit", "omni"]
    assert State.zones!(done, "p").draw == ["block"]
    assert State.zones!(done, "p").discard == []
    assert TurnStats.get(done, "p").cards_played == 3
  end

  test "two nested Third Eye choices preserve parent cleanup and the later shuffle" do
    {state, catalog} =
      build(["up"], ["tail", "third"], %{"tail" => "BGDazed", "third" => "BGThirdEye"})

    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("up"))
    {first, _} = choose(searching, ["third"])
    assert length(State.zones!(first, "p").playing) == 3
    {second, _} = choose(first, [])
    assert State.zones!(second, "p").playing == ["up", "third"]
    assert State.zones!(second, "p").exhaust == []
    {done, _} = choose(second, [])
    assert State.actor!(done, "p").block == 4
    assert State.zones!(done, "p").exhaust == ["third", "up"]
    assert State.zones!(done, "p").known_top == ["tail"]
    assert done.card_copies == %{}
  end

  test "Finesse draws in the original order before Omniscience's shuffle, correcting Python timing" do
    {state, catalog} =
      build(
        ["omni"],
        ["low", "high", "finesse"],
        %{"low" => "BGDazed", "high" => "BGBurn", "finesse" => "BGFinesse"},
        known: true,
        seed: 42
      )

    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("omni"))
    {done, trace} = choose(searching, ["finesse"])
    assert State.zones!(done, "p").hand == ["high", "low"]
    assert State.zones!(done, "p").draw == []
    assert done.rng == state.rng
    assert State.zones!(done, "p").exhaust == ["finesse", "omni"]

    assert Enum.find_index(trace, &(&1.op == :shuffle_draw_pile)) >
             Enum.find_index(trace, &(&1.op == :card_cleanup))
  end

  test "child Exhaust reactions finish before shuffle and parent Exhaust, with serialized continuation" do
    {state, catalog} = build(["omni"], ["block"], %{"block" => "BGDefend_W"})

    {state, _} =
      PowerChange.resolve(
        state,
        PowerChange.new(
          :apply_power,
          "p",
          Powers.FeelNoPain.definition(),
          Quantity.literal(:count, 1)
        )
      )

    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("omni"))
    {waiting, _} = choose(searching, ["block"])
    assert State.actor!(waiting, "p").block == 2
    assert State.zones!(waiting, "p").exhaust == ["block"]
    assert State.zones!(waiting, "p").playing == ["omni"]
    [id] = Reactions.available(waiting)

    {parent_done, _} =
      Reactions.resolve(Codec.decode_state(Codec.encode_state(waiting)), id, catalog: catalog)

    assert State.actor!(parent_done, "p").block == 3
    assert State.zones!(parent_done, "p").exhaust == ["block", "omni"]
    [id] = Reactions.available(parent_done)
    {done, _} = Reactions.resolve(parent_done, id, catalog: catalog)
    assert State.actor!(done, "p").block == 4
    assert TurnStats.get(done, "p").cards_exhausted == 2
  end

  test "empty search still finishes Omniscience; a final copy kill completes both physical Exhausts" do
    {empty, catalog} = build(["omni"], [], %{})
    {done, _} = CardPlay.play(empty, catalog, "p", Action.play_card("omni"))
    assert done.pending_choice == nil
    assert State.zones!(done, "p").exhaust == ["omni"]
    assert State.actor!(done, "p").energy == 3
    {state, catalog} = build(["omni"], ["hit"], %{"hit" => "BGStrike_W"})
    state = State.put_actor(state, "e", Actor.new(:enemy, 1, 1))
    {searching, _} = CardPlay.play(state, catalog, "p", Action.play_card("omni"))
    {won, trace} = choose(searching, ["hit"])
    assert State.outcome(won) == :won
    assert State.zones!(won, "p").exhaust == ["hit", "omni"]
    assert State.zones!(won, "p").playing == []
    assert won.card_copies == %{}
    refute Enum.any?(trace, &(&1.op == :shuffle_draw_pile))
    assert Codec.decode_state(Codec.encode_state(won)) == won
  end
end
