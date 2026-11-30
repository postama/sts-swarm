defmodule Spire.RunTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.Cards
  alias Spire.RunMap.Room

  defp items do
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike], %{"a" => strike.key})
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

    arrive = fn run -> run |> Run.step({:enter_room, "start"}) |> Run.step(:finish_room) end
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
end
