defmodule SpireML.ScenarioTest do
  use ExUnit.Case, async: true

  alias Spire.{ModelObservation, Run, RunMap}
  alias SpireML.Scenario

  @acts ["exordium", "city", "beyond"]
  @recipe %{"mode" => "run", "cards" => ["BGStrike_R"], "copies" => 1}

  test "board_game maps and default run recipes deal the bundled Act I–III layouts" do
    explicit = Scenario.build(Map.put(@recipe, "maps", "board_game"), 42)
    defaulted = Scenario.build(@recipe, 42)
    assert explicit == defaulted

    {run, _} = explicit
    assert RunMap.room!(run.maps.exordium, "boss").row == 12
    assert RunMap.room!(run.maps.city, "boss").row == 9
    assert RunMap.room!(run.maps.beyond, "boss").row == 8

    runs =
      for seed <- 1..20, do: elem(Scenario.build(Map.put(@recipe, "maps", "board_game"), seed), 0)

    assert Enum.uniq_by(runs, & &1.maps.exordium.paths) |> length() == 2
  end

  test "seeded run recipes deal all three acts and observe the current act after advancement" do
    layouts =
      Map.new(@acts, fn act ->
        variants =
          if act == "exordium", do: [layout(act), layout("alternate")], else: [layout(act)]

        {act, variants}
      end)

    recipe =
      Map.merge(@recipe, %{
        "map_layouts" => layouts,
        "act_four_unlocked" => true
      })

    prepared = Scenario.prepare(recipe)
    {run, rng} = Scenario.build(prepared, 42)
    assert {run, rng} == Scenario.build(recipe, 42)
    {other, _} = Scenario.build(prepared, 43)
    refute run.maps == other.maps

    city = run |> finish_opening() |> advance()

    for current <- [run, city, advance(city)],
        act = Atom.to_string(current.region) do
      map = current.maps[current.region]
      assert Enum.any?(layouts[act], &(&1["start"] == map.start))
      assert Enum.count(Map.values(map.rooms), & &1.burning) == 1

      observation = ModelObservation.observe(current)
      assert observation.region == current.region
      assert observation.map.start == map.start
      assert observation.map.paths.items == MapSet.new(map.paths)
      assert observation.boss

      for room <- observation.map.rooms.items do
        placed = RunMap.room!(map, room.key)
        assert room.kind == placed.kind
        assert room.burning == placed.burning
        assert room.token_back == placed.token_back
      end
    end
  end

  test "explicit maps still accept a fixed route using every room kind" do
    kinds = ~w(combat elite event campfire treasure shop boss)
    rooms = Enum.with_index(kinds, fn kind, row -> [kind, row, kind] end)
    paths = Enum.zip_with(kinds, tl(kinds), &[&1, &2])
    acts = Map.new(@acts, &{&1, %{"rooms" => rooms, "paths" => paths, "start" => "combat"}})
    {run, _} = Scenario.build(Map.put(@recipe, "acts", acts), 42)

    for map <- Map.values(run.maps) do
      assert Enum.map(RunMap.observe(map).rooms, &Atom.to_string(&1.kind)) == kinds
      assert map.paths == Enum.map(paths, &List.to_tuple/1)
    end
  end

  defp finish_opening(%Run{phase: :entry} = run), do: run

  defp finish_opening(run) do
    action = hd(Run.legal_actions(run))
    run |> Run.step(action) |> finish_opening()
  end

  # Start from the post-boss checkpoint to exercise act entry without simulating the fights.
  defp advance(run), do: Run.step(%{run | phase: :boss_defeated}, :advance_region)

  defp layout(prefix) do
    spaces = ["combat"] ++ List.duplicate("dark", 8) ++ List.duplicate("light", 7) ++ ["boss"]
    rooms = Enum.with_index(spaces, fn space, row -> ["#{prefix}/#{row}", row, space] end)
    keys = Enum.map(rooms, &hd/1)
    %{"rooms" => rooms, "paths" => Enum.zip_with(keys, tl(keys), &[&1, &2]), "start" => hd(keys)}
  end
end
