defmodule Spire.RunEventTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.{Cards, Events}
  alias Spire.RunMap.Room

  defp run(events, options \\ []) do
    strike = Cards.fetch!("BGStrike_R")
    rare = Cards.fetch!("BGFeed")
    curse = Cards.fetch!("BGInjury")

    catalog =
      Catalog.new([strike, strike.upgrade, rare, curse], %{
        "a" => strike.key,
        "b" => rare.key,
        "c" => curse.key
      })

    state = State.new(%{"p" => Actor.new(:player, 12, 12, gold: 8)})

    items =
      RunItems.new(state, "p", catalog, ["a", "b", "c"],
        decks: Keyword.get(options, :decks, %{normal: [strike], curse: [curse], rare: [rare]}),
        bottled: Keyword.get(options, :bottled, [])
      )

    map = RunMap.new([%Room{key: "event", row: 0, kind: :event}], [], "event")
    Run.new(items, %{exordium: map}, Keyword.put(options, :event_decks, %{exordium: events}))
  end

  test "an Event reveals only its current card and returns it to the bottom" do
    a = run(["BGThe Cleric", "BGBeggar", "BGDesigner"])
    b = run(["BGThe Cleric", "BGDesigner", "BGBeggar"])
    a = Run.step(a, {:enter_room, "event"})
    b = Run.step(b, {:enter_room, "event"})
    assert Run.observe(a) == Run.observe(b)
    assert Run.observe(a).event.key == "BGThe Cleric"
    refute inspect(Run.observe(a)) =~ "BGBeggar"

    a = Run.step(a, {:event, "remove"})
    assert State.actor!(a.items.state, "p").gold == 5
    refute {:event, "leave"} in Run.legal_actions(a)

    a = Run.step(a, {:item, {:choose_run_cards, ["a"]}})
    assert a.items.deck == ["b", "c"]
    assert a.event_decks.exordium == ["BGBeggar", "BGDesigner", "BGThe Cleric"]
    assert Run.observe(a).event == nil
  end

  test "Falling reveals physical copies and respects bottled eligibility" do
    entered =
      ["BGFalling"]
      |> run(bottled: ["b"])
      |> Run.step({:enter_room, "event"})

    ids = Run.observe(entered).event.revealed_cards
    assert Enum.sort(ids) == ["a", "b", "c"]
    slot = Enum.find_index(ids, &(&1 == "b"))

    refute {:event, Enum.at(["lose_first", "lose_second", "lose_third"], slot)} in Run.legal_actions(
             entered
           )
  end

  test "Bonfire uses the selected physical card's rarity in ordered effects" do
    entered = ["BGBonfire Elementals"] |> run() |> Run.step({:enter_room, "event"})
    injured = put_in(entered.items.state.actors["p"].hp, 4)
    rare = Run.step(injured, {:event, "offer_card", {:card, "b"}})
    curse = Run.step(injured, {:event, "offer_card", {:card, "c"}})

    assert State.actor!(rare.items.state, "p").hp == 12
    assert rare.items.deck == ["a", "c"]
    assert State.actor!(curse.items.state, "p").hp == 3
    assert curse.items.deck == ["a", "b"]
  end

  test "Purifier removes purgeable Curses without touching bottled physical copies" do
    assert Events.fetch!("BGPurificationShrine").key == "BGPurificationShrine"

    entered = ["BGPurificationShrine"] |> run(bottled: ["c"]) |> Run.step({:enter_room, "event"})
    run = Run.step(entered, {:event, "cleanse"})
    assert run.items.deck == ["a", "b", "c"]
  end
end
