defmodule Spire.RunTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room

  defp items do
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"a" => strike.key})
    state = State.new(%{"p" => Actor.new(:player, 12, 12)})
    RunItems.new(state, "p", catalog, ["a"])
  end

  defp room(key, row, kind, options \\ []) do
    struct!(Room, [key: key, row: row, kind: kind] ++ options)
  end

  defp run(rooms, paths, options) do
    start = hd(rooms).key
    Run.new(items(), %{exordium: RunMap.new(rooms, paths, start)}, options)
  end

  test "run observations and actions cannot distinguish face-down contents or hidden deck order" do
    start = room("start", 0, :campfire)
    face_down = room("middle", 1, :elite, token: true, burning: true)
    paths = [{"start", "middle"}]

    first = run([start, face_down], paths, uncertain_future: true, seed: 13)

    second =
      run([start, %{face_down | kind: :event, burning: false}], paths,
        uncertain_future: true,
        seed: 91
      )

    assert first.rng != second.rng
    assert first.encounter_decks != second.encounter_decks
    assert Run.observe(first) == Run.observe(second)

    arrive = fn run -> run |> Run.step({:enter_room, "start"}) |> Run.step(:rest) end
    first = arrive.(first)
    second = arrive.(second)
    assert Run.observe(first) == Run.observe(second)

    assert Run.observe(Run.step(first, {:enter_room, "middle"})).room == :elite
    assert Run.observe(Run.step(second, {:enter_room, "middle"})).room == :event
  end

  test "scheduler draws only the current encounter and starts it reproducibly" do
    run =
      [room("start", 0, :combat)]
      |> run([],
        seed: 12,
        encounter_decks: %{exordium: %{combat: ["BGCultist", "BGNotRevealed"]}}
      )
      |> Run.step({:enter_room, "start"})

    assert Run.legal_actions(run) == [:begin_combat]
    first = Run.step(run, :begin_combat)
    second = Run.step(run, :begin_combat)
    assert first == second
    assert Run.observe(first).combat.enemy_order == ["@enemy/0"]
    assert first.encounter_decks.exordium.combat == ["BGNotRevealed"]
    refute inspect(Run.observe(first)) =~ "BGNotRevealed"
  end

  test "a campfire spends one action on a specific physical card or three HP" do
    run =
      [room("start", 0, :campfire), room("next", 1, :boss)]
      |> run([{"start", "next"}], [])
      |> Run.step({:enter_room, "start"})

    injured = put_in(run.items.state.actors["p"].hp, 5)
    assert Run.legal_actions(injured) == [:rest, {:smith, "a"}]
    healed = Run.step(injured, :rest)
    assert State.actor!(healed.items.state, "p").hp == 8
    assert Run.legal_actions(healed) == [{:enter_room, "next"}]
    assert_raise ArgumentError, fn -> Run.step(healed, {:smith, "a"}) end

    upgraded = Run.step(injured, {:smith, "a"})
    assert Catalog.card!(upgraded.items.catalog, "a").key == "BGStrike_R+"
    assert State.actor!(upgraded.items.state, "p").hp == 5
  end

  test "Ascension starts with its HP, Curse and potion limit modifiers" do
    run = run([room("first", 0, :combat)], [], ascension: 9)
    assert %{hp: 10, max_hp: 11} = State.actor!(run.items.state, "p")
    assert %{limit: 2} = Spire.PotionInventory.get(run.items.state, "p")
    assert [bane, "a"] = run.items.deck
    assert Catalog.card!(run.items.catalog, run.items.state, bane).key == "BGAscendersBane"
  end

  test "Act transitions heal by the Ascension rule and preserve the rare deck" do
    map = RunMap.new([room("first", 0, :boss)], [], "first")
    strike = Cards.fetch!("BGStrike_R")

    for {level, expected} <- [{0, 12}, {6, 7}] do
      items = %{items() | decks: %{normal: [strike], rare: [:fixture]}}
      run = Run.new(items, %{exordium: map, city: map}, ascension: level)
      run = put_in(run.items.state.actors["p"].hp, 3)
      run = Run.step(%{run | phase: :boss_defeated}, :advance_region)
      assert Run.observe(run).region == :city
      assert Run.observe(run).position == nil
      assert State.actor!(run.items.state, "p").hp == expected
      assert run.items.decks.rare == [:fixture]
    end
  end
end
