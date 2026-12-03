defmodule Spire.RunMapTest do
  use ExUnit.Case, async: true

  alias Spire.RunMap
  alias Spire.RunMap.Room

  test "concealed token contents cannot distinguish maps with the same paths" do
    start = %Room{key: "start", row: 0, kind: :combat}
    token = %Room{key: "middle", row: 1, kind: :elite, burning: true, token: true}
    boss = %Room{key: "boss", row: 2, kind: :boss}
    paths = [{"start", "middle"}, {"middle", "boss"}]
    first = RunMap.new([start, token, boss], paths, "start")
    other = RunMap.new([start, %{token | kind: :event, burning: false}, boss], paths, "start")

    assert RunMap.observe(first, ["start"], true) == RunMap.observe(other, ["start"], true)
    assert RunMap.exits(first, "start") == ["middle"]
    assert RunMap.above(first, "start") == ["middle", "boss"]

    assert [_, %{kind: :elite, burning: true}, %{kind: :boss}] =
             RunMap.observe(first, ["start", "middle"], true).rooms
  end

  test "paths climb exactly one row" do
    rooms = [
      %Room{key: "start", row: 0, kind: :combat},
      %Room{key: "boss", row: 2, kind: :boss}
    ]

    assert_raise ArgumentError, fn -> RunMap.new(rooms, [{"start", "boss"}], "start") end
  end

  test "the Act IV route uses its fixed spaces and the Ascension 11 variant" do
    ordinary = RunMap.ending(10)
    harder = RunMap.ending(11)
    assert RunMap.exits(ordinary, ordinary.start) == ["act4_shop"]
    assert RunMap.exits(ordinary, "act4_shop") == ["act4_heart"]
    assert RunMap.room!(ordinary, "act4_heart").row == 2
    refute Map.has_key?(ordinary.rooms, "act4_guardians")
    assert RunMap.exits(harder, "act4_shop") == ["act4_guardians"]
    assert RunMap.room!(harder, "act4_guardians").kind == :elite
    assert RunMap.exits(harder, "act4_guardians") == ["act4_heart"]
  end

  test "the Burning Elite replaces one token space and stays face down under Uncertain Future" do
    start = %Room{key: "first", row: 0, kind: :combat}

    rooms = [
      %Room{key: "left", row: 1, kind: :combat, token: true, token_back: :dark},
      %Room{key: "right", row: 1, kind: :combat, token: true, token_back: :light}
    ]

    map = RunMap.new([start | rooms], [{"first", "left"}, {"first", "right"}], "first")
    rng = Spire.RNG.new(3)
    {dealt, next_rng} = RunMap.mark_burning_elite(map, rng)
    assert {dealt, next_rng} == RunMap.mark_burning_elite(map, rng)
    assert %{kind: :elite, burning: true} = RunMap.room!(dealt, "left")
    assert %{kind: :combat, burning: false} = RunMap.room!(dealt, "right")
    assert RunMap.observe(dealt, ["first"], true) == RunMap.observe(map, ["first"], true)
    assert RunMap.clear_burning_elites(dealt) == map
  end
end
