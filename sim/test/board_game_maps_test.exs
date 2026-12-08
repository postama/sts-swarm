defmodule Spire.BoardGameMapsTest do
  use ExUnit.Case, async: true

  alias Spire.{Actor, Catalog, Codec, ModelObservation, RNG, Run, RunItems, RunMap, State}
  alias Spire.Content.BoardGame.{Cards, Maps}

  test "bundled standard layouts validate all four boards, Act I selection, token pools, and Act I–III progression" do
    standard = Maps.standard_layouts()
    assert Map.keys(standard) |> Enum.sort() == [:beyond, :city, :exordium]
    assert length(standard.exordium) == 2
    assert length(standard.city) == 1
    assert length(standard.beyond) == 1

    deals = for seed <- 1..20, do: Maps.generate(seed)
    assert Maps.generate(42) == Maps.generate(42, standard)

    exordium_shapes = Enum.uniq_by(deals, & &1.exordium.paths)
    assert length(exordium_shapes) == 2

    [side_a, side_b] = standard.exordium
    assert Enum.any?(exordium_shapes, &(&1.exordium.paths == side_a.paths))
    assert Enum.any?(exordium_shapes, &(&1.exordium.paths == side_b.paths))

    for maps <- deals, {act, map} <- maps do
      source = Enum.find(standard[act], &(&1.paths == map.paths))
      assert source
      assert map.start == "r0_1"
      assert RunMap.room!(map, "boss").kind == :boss
      assert pool(map, :dark) == %{combat: 3, elite: 3, event: 2}
      assert pool(map, :light) == %{campfire: 3, combat: 1, event: 1, shop: 2}
    end

    # Verify full Act I -> Act II -> Act III progression on bundled maps.
    maps = Maps.generate(42)
    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"strike" => strike.key})

    items =
      RunItems.new(State.new(%{"p" => Actor.new(:player, 12, 12)}), "p", catalog, ["strike"])

    act1 = Run.board_game(items, maps, :ironclad, seed: 42, neow: false)
    assert act1.region == :exordium
    assert RunMap.room!(act1.maps.exordium, "boss").row == 12

    act2 = Run.step(%{act1 | phase: :boss_defeated}, :advance_region)
    assert act2.region == :city
    assert RunMap.room!(act2.maps.city, "boss").row == 9

    act3 = Run.step(%{act2 | phase: :boss_defeated}, :advance_region)
    assert act3.region == :beyond
    assert RunMap.room!(act3.maps.beyond, "boss").row == 8
  end

  test "seeded setup chooses a supplied variant and varies the deal without changing its paths" do
    acts = %{layouts() | exordium: [layout("first"), layout("second")]}
    first = Maps.generate(42, acts)
    assert first == Maps.generate(42, acts)
    assert Map.keys(first) |> Enum.sort() == [:beyond, :city, :exordium]

    deals = for seed <- 1..20, do: Maps.generate(seed, acts)
    assert Enum.uniq_by(deals, & &1.exordium.start) |> length() == 2
    assert Enum.uniq_by(deals, & &1.city.rooms) |> length() > 1

    for {act, map} <- first do
      source = Enum.find(acts[act], &(&1.start == map.start))
      assert map.paths == source.paths

      for {key, row, space} <- source.rooms do
        room = RunMap.room!(map, key)
        assert room.row == row

        if space in [:dark, :light] do
          assert room.token and room.token_back == space
        else
          assert room.kind == space and not room.token and is_nil(room.token_back)
        end
      end

      assert pool(map, :dark) == %{combat: 3, elite: 3, event: 2}
      assert pool(map, :light) == %{campfire: 3, combat: 1, event: 1, shop: 2}
    end
  end

  test "rejects a layout with an incomplete token pool or a disconnected route" do
    [city] = layouts().city
    missing_token = %{city | rooms: Enum.reject(city.rooms, &match?({"city-d1", _, _}, &1))}
    disconnected = %{city | paths: tl(city.paths)}

    assert_raise ArgumentError, ~r/eight dark slots/, fn ->
      Maps.generate(1, %{layouts() | city: [missing_token]})
    end

    assert_raise ArgumentError, ~r/connect a printed starting encounter/, fn ->
      Maps.generate(1, %{layouts() | city: [disconnected]})
    end
  end

  test "Burning Elite replaces exactly one dark encounter and is visible before entry" do
    maps = Maps.generate(19, layouts())
    original = maps.exordium
    {marked, _} = RunMap.mark_burning_elite(original, RNG.new(19))
    assert [burning] = Enum.filter(Map.values(marked.rooms), & &1.burning)
    assert %{token_back: :dark, kind: :elite, token: true} = burning
    assert %{kind: :combat} = RunMap.room!(original, burning.key)
    assert RunMap.clear_burning_elites(marked) == original

    assert observed_room(marked, burning.key) == %{
             key: burning.key,
             row: burning.row,
             kind: :elite,
             burning: true,
             token_back: :dark
           }

    assert %{kind: :combat} = observed_room(marked, original.start)

    strike = Cards.fetch!("BGStrike_R")
    catalog = Catalog.new([strike, strike.upgrade], %{"strike" => strike.key})

    items =
      RunItems.new(State.new(%{"p" => Actor.new(:player, 12, 12)}), "p", catalog, ["strike"])

    run =
      Run.board_game(items, maps, :ironclad,
        seed: 19,
        neow: false,
        act_four_unlocked: true
      )

    assert [burning] = Enum.filter(Map.values(run.maps.exordium.rooms), & &1.burning)
    assert %{kind: :combat, token_back: :dark} = RunMap.room!(original, burning.key)
    assert Codec.decode_run(Codec.encode_run(run)) == run

    assert Enum.find(ModelObservation.observe(run).map.rooms.items, &(&1.key == burning.key)) ==
             observed_room(run.maps.exordium, burning.key)
  end

  defp pool(map, back) do
    map.rooms
    |> Map.values()
    |> Enum.filter(&(&1.token_back == back))
    |> Enum.frequencies_by(& &1.kind)
  end

  defp observed_room(map, key) do
    Enum.find(RunMap.observe(map).rooms, &(&1.key == key))
  end

  defp layouts do
    Map.new([:exordium, :city, :beyond], &{&1, [layout(Atom.to_string(&1))]})
  end

  # Synthetic test layout with two parallel routes and a shared final campfire.
  defp layout(prefix) do
    start = "#{prefix}-start"
    dark = for index <- 1..8, do: "#{prefix}-d#{index}"
    light = for index <- 1..7, do: "#{prefix}-l#{index}"
    treasure = "#{prefix}-treasure"
    rest = "#{prefix}-rest"
    boss = "#{prefix}-boss"

    rooms =
      [{start, 0, :combat}, {treasure, 8, :treasure}, {rest, 9, :campfire}, {boss, 10, :boss}] ++
        Enum.with_index(dark, &{&1, &2 + 1, :dark}) ++
        Enum.with_index(light, &{&1, &2 + 1, :light})

    left = [start | dark] ++ [rest, boss]
    right = [start | light] ++ [treasure, rest]
    %{rooms: rooms, paths: Enum.zip(left, tl(left)) ++ Enum.zip(right, tl(right)), start: start}
  end
end
