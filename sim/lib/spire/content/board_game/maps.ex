defmodule Spire.Content.BoardGame.Maps do
  @moduledoc """
  Seeded Act I–III map setup for the board game's printed layouts or supplied layouts.

  Each Act has a nonempty list of layout variants. A layout contains `:start`,
  `:paths` (pairs of room keys), and `:rooms` (triples of key, row, and either
  a printed room kind or a token back, `:dark` or `:light`). Each layout uses
  eight dark slots and seven light slots. See `docs/catalog.md` for evidence.
  """

  alias Spire.{RNG, RunMap}
  alias Spire.RunMap.Room

  @acts [:exordium, :city, :beyond]
  @dark [:combat, :combat, :combat, :elite, :elite, :elite, :event, :event]
  @light [:campfire, :campfire, :campfire, :combat, :event, :shop, :shop]

  @doc false
  def token_pools, do: %{dark: @dark, light: @light}

  @doc "Returns the verified printed Act I–III map layouts (two Act I faces, Act II, Act III)."
  def standard_layouts do
    %{
      exordium: [exordium_side_a(), exordium_side_b()],
      city: [city_layout()],
      beyond: [beyond_layout()]
    }
  end

  @doc "Selects a layout per Act and deals fresh pools of map tokens."
  def generate(seed, layouts \\ standard_layouts()) do
    {maps, _rng} =
      Enum.map_reduce(@acts, RNG.new(seed), fn act, rng ->
        case Map.fetch!(layouts, act) do
          [layout] ->
            {map, rng} = deal(layout, rng)
            {{act, map}, rng}

          [_ | _] = variants ->
            {choice, rng} = RNG.random(rng)
            {map, rng} = deal(Enum.at(variants, trunc(choice * length(variants))), rng)
            {{act, map}, rng}

          [] ->
            raise ArgumentError, "expected at least one map layout for #{act}"
        end
      end)

    Map.new(maps)
  end

  defp exordium_side_a do
    %{
      start: "r0_1",
      rooms: [
        {"r0_1", 0, :combat},
        {"r1_1", 1, :event},
        {"r1_2", 1, :event},
        {"r1_3", 1, :event},
        {"r2_1", 2, :combat},
        {"r2_2", 2, :combat},
        {"r2_3", 2, :event},
        {"r3_1", 3, :shop},
        {"r3_2", 3, :light},
        {"r3_3", 3, :event},
        {"r3_4", 3, :combat},
        {"r4_1", 4, :dark},
        {"r4_2", 4, :combat},
        {"r4_3", 4, :light},
        {"r4_4", 4, :light},
        {"r5_1", 5, :event},
        {"r5_2", 5, :dark},
        {"r5_3", 5, :combat},
        {"r5_4", 5, :dark},
        {"r6_1", 6, :treasure},
        {"r6_2", 6, :treasure},
        {"r6_3", 6, :treasure},
        {"r6_4", 6, :treasure},
        {"r7_1", 7, :combat},
        {"r7_2", 7, :dark},
        {"r7_3", 7, :dark},
        {"r8_1", 8, :light},
        {"r8_2", 8, :event},
        {"r8_3", 8, :light},
        {"r8_4", 8, :light},
        {"r9_1", 9, :elite},
        {"r9_2", 9, :light},
        {"r9_3", 9, :event},
        {"r9_4", 9, :dark},
        {"r10_1", 10, :event},
        {"r10_2", 10, :dark},
        {"r10_3", 10, :dark},
        {"r10_4", 10, :event},
        {"r11_1", 11, :campfire},
        {"r11_2", 11, :campfire},
        {"r11_3", 11, :campfire},
        {"r11_4", 11, :campfire},
        {"boss", 12, :boss}
      ],
      paths: [
        {"r0_1", "r1_1"},
        {"r0_1", "r1_2"},
        {"r0_1", "r1_3"},
        {"r1_1", "r2_1"},
        {"r1_2", "r2_2"},
        {"r1_3", "r2_3"},
        {"r2_1", "r3_1"},
        {"r2_1", "r3_2"},
        {"r2_2", "r3_2"},
        {"r2_2", "r3_3"},
        {"r2_3", "r3_4"},
        {"r3_1", "r4_1"},
        {"r3_2", "r4_2"},
        {"r3_3", "r4_3"},
        {"r3_4", "r4_4"},
        {"r4_1", "r5_1"},
        {"r4_2", "r5_1"},
        {"r4_2", "r5_2"},
        {"r4_3", "r5_2"},
        {"r4_3", "r5_3"},
        {"r4_4", "r5_4"},
        {"r5_1", "r6_1"},
        {"r5_2", "r6_1"},
        {"r5_2", "r6_2"},
        {"r5_3", "r6_2"},
        {"r5_3", "r6_3"},
        {"r5_4", "r6_4"},
        {"r6_1", "r7_1"},
        {"r6_1", "r7_2"},
        {"r6_2", "r7_2"},
        {"r6_3", "r7_3"},
        {"r6_4", "r7_3"},
        {"r7_1", "r8_1"},
        {"r7_2", "r8_2"},
        {"r7_2", "r8_3"},
        {"r7_3", "r8_3"},
        {"r7_3", "r8_4"},
        {"r8_1", "r9_1"},
        {"r8_2", "r9_2"},
        {"r8_3", "r9_3"},
        {"r8_4", "r9_4"},
        {"r9_1", "r10_1"},
        {"r9_2", "r10_2"},
        {"r9_2", "r10_3"},
        {"r9_3", "r10_3"},
        {"r9_4", "r10_4"},
        {"r10_1", "r11_1"},
        {"r10_2", "r11_2"},
        {"r10_3", "r11_3"},
        {"r10_4", "r11_4"},
        {"r11_1", "boss"},
        {"r11_2", "boss"},
        {"r11_3", "boss"},
        {"r11_4", "boss"}
      ]
    }
  end

  defp exordium_side_b do
    %{
      start: "r0_1",
      rooms: [
        {"r0_1", 0, :combat},
        {"r1_1", 1, :event},
        {"r1_2", 1, :event},
        {"r1_3", 1, :event},
        {"r2_1", 2, :event},
        {"r2_2", 2, :combat},
        {"r2_3", 2, :combat},
        {"r3_1", 3, :combat},
        {"r3_2", 3, :light},
        {"r3_3", 3, :event},
        {"r3_4", 3, :event},
        {"r4_1", 4, :dark},
        {"r4_2", 4, :combat},
        {"r4_3", 4, :dark},
        {"r4_4", 4, :light},
        {"r5_1", 5, :light},
        {"r5_2", 5, :light},
        {"r5_3", 5, :dark},
        {"r6_1", 6, :treasure},
        {"r6_2", 6, :treasure},
        {"r6_3", 6, :treasure},
        {"r7_1", 7, :combat},
        {"r7_2", 7, :event},
        {"r7_3", 7, :dark},
        {"r7_4", 7, :combat},
        {"r8_1", 8, :dark},
        {"r8_2", 8, :light},
        {"r8_3", 8, :dark},
        {"r9_1", 9, :light},
        {"r9_2", 9, :combat},
        {"r9_3", 9, :event},
        {"r9_4", 9, :light},
        {"r10_1", 10, :dark},
        {"r10_2", 10, :shop},
        {"r10_3", 10, :dark},
        {"r10_4", 10, :event},
        {"r11_1", 11, :campfire},
        {"r11_2", 11, :campfire},
        {"r11_3", 11, :campfire},
        {"r11_4", 11, :campfire},
        {"boss", 12, :boss}
      ],
      paths: [
        {"r0_1", "r1_1"},
        {"r0_1", "r1_2"},
        {"r0_1", "r1_3"},
        {"r1_1", "r2_1"},
        {"r1_2", "r2_2"},
        {"r1_3", "r2_3"},
        {"r2_1", "r3_1"},
        {"r2_2", "r3_2"},
        {"r2_2", "r3_3"},
        {"r2_3", "r3_3"},
        {"r2_3", "r3_4"},
        {"r3_1", "r4_1"},
        {"r3_2", "r4_1"},
        {"r3_2", "r4_2"},
        {"r3_3", "r4_3"},
        {"r3_4", "r4_4"},
        {"r4_1", "r5_1"},
        {"r4_2", "r5_1"},
        {"r4_2", "r5_2"},
        {"r4_3", "r5_2"},
        {"r4_4", "r5_3"},
        {"r5_1", "r6_1"},
        {"r5_1", "r6_2"},
        {"r5_2", "r6_2"},
        {"r5_2", "r6_3"},
        {"r5_3", "r6_3"},
        {"r6_1", "r7_1"},
        {"r6_2", "r7_2"},
        {"r6_2", "r7_3"},
        {"r6_3", "r7_3"},
        {"r6_3", "r7_4"},
        {"r7_1", "r8_1"},
        {"r7_2", "r8_1"},
        {"r7_2", "r8_2"},
        {"r7_3", "r8_2"},
        {"r7_4", "r8_3"},
        {"r8_1", "r9_1"},
        {"r8_1", "r9_2"},
        {"r8_2", "r9_2"},
        {"r8_2", "r9_3"},
        {"r8_3", "r9_4"},
        {"r9_1", "r10_1"},
        {"r9_2", "r10_2"},
        {"r9_3", "r10_3"},
        {"r9_4", "r10_3"},
        {"r9_4", "r10_4"},
        {"r10_1", "r11_1"},
        {"r10_2", "r11_2"},
        {"r10_3", "r11_3"},
        {"r10_4", "r11_4"},
        {"r11_1", "boss"},
        {"r11_2", "boss"},
        {"r11_3", "boss"},
        {"r11_4", "boss"}
      ]
    }
  end

  defp city_layout do
    %{
      start: "r0_1",
      rooms: [
        {"r0_1", 0, :combat},
        {"r1_1", 1, :combat},
        {"r1_2", 1, :event},
        {"r1_3", 1, :event},
        {"r2_1", 2, :shop},
        {"r2_2", 2, :light},
        {"r2_3", 2, :combat},
        {"r3_1", 3, :dark},
        {"r3_2", 3, :dark},
        {"r3_3", 3, :combat},
        {"r3_4", 3, :light},
        {"r4_1", 4, :light},
        {"r4_2", 4, :light},
        {"r4_3", 4, :dark},
        {"r4_4", 4, :dark},
        {"r5_1", 5, :dark},
        {"r5_2", 5, :dark},
        {"r5_3", 5, :dark},
        {"r5_4", 5, :light},
        {"r5_5", 5, :light},
        {"r6_1", 6, :event},
        {"r6_2", 6, :light},
        {"r6_3", 6, :event},
        {"r6_4", 6, :event},
        {"r7_1", 7, :dark},
        {"r7_2", 7, :combat},
        {"r7_3", 7, :event},
        {"r7_4", 7, :elite},
        {"r8_1", 8, :campfire},
        {"r8_2", 8, :campfire},
        {"r8_3", 8, :campfire},
        {"r8_4", 8, :campfire},
        {"boss", 9, :boss}
      ],
      paths: [
        {"r0_1", "r1_1"},
        {"r0_1", "r1_2"},
        {"r0_1", "r1_3"},
        {"r1_1", "r2_1"},
        {"r1_2", "r2_2"},
        {"r1_3", "r2_3"},
        {"r2_1", "r3_1"},
        {"r2_2", "r3_2"},
        {"r2_2", "r3_3"},
        {"r2_3", "r3_3"},
        {"r2_3", "r3_4"},
        {"r3_1", "r4_1"},
        {"r3_1", "r4_2"},
        {"r3_2", "r4_2"},
        {"r3_3", "r4_2"},
        {"r3_3", "r4_3"},
        {"r3_4", "r4_4"},
        {"r4_1", "r5_1"},
        {"r4_1", "r5_2"},
        {"r4_2", "r5_2"},
        {"r4_2", "r5_3"},
        {"r4_3", "r5_3"},
        {"r4_3", "r5_4"},
        {"r4_4", "r5_4"},
        {"r4_4", "r5_5"},
        {"r5_1", "r6_1"},
        {"r5_2", "r6_2"},
        {"r5_3", "r6_2"},
        {"r5_3", "r6_3"},
        {"r5_4", "r6_3"},
        {"r5_5", "r6_4"},
        {"r6_1", "r7_1"},
        {"r6_2", "r7_1"},
        {"r6_2", "r7_2"},
        {"r6_3", "r7_3"},
        {"r6_3", "r7_4"},
        {"r6_4", "r7_4"},
        {"r7_1", "r8_1"},
        {"r7_2", "r8_2"},
        {"r7_3", "r8_3"},
        {"r7_4", "r8_4"},
        {"r8_1", "boss"},
        {"r8_2", "boss"},
        {"r8_3", "boss"},
        {"r8_4", "boss"}
      ]
    }
  end

  defp beyond_layout do
    %{
      start: "r0_1",
      rooms: [
        {"r0_1", 0, :combat},
        {"r1_1", 1, :event},
        {"r1_2", 1, :event},
        {"r1_3", 1, :combat},
        {"r2_1", 2, :light},
        {"r2_2", 2, :light},
        {"r2_3", 2, :dark},
        {"r2_4", 2, :event},
        {"r3_1", 3, :dark},
        {"r3_2", 3, :event},
        {"r3_3", 3, :light},
        {"r3_4", 3, :light},
        {"r4_1", 4, :combat},
        {"r4_2", 4, :light},
        {"r4_3", 4, :dark},
        {"r4_4", 4, :dark},
        {"r5_1", 5, :light},
        {"r5_2", 5, :dark},
        {"r5_3", 5, :combat},
        {"r5_4", 5, :light},
        {"r5_5", 5, :event},
        {"r6_1", 6, :dark},
        {"r6_2", 6, :shop},
        {"r6_3", 6, :dark},
        {"r6_4", 6, :dark},
        {"r7_1", 7, :campfire},
        {"r7_2", 7, :campfire},
        {"r7_3", 7, :campfire},
        {"r7_4", 7, :campfire},
        {"boss", 8, :boss}
      ],
      paths: [
        {"r0_1", "r1_1"},
        {"r0_1", "r1_2"},
        {"r0_1", "r1_3"},
        {"r1_1", "r2_1"},
        {"r1_2", "r2_2"},
        {"r1_2", "r2_3"},
        {"r1_3", "r2_4"},
        {"r2_1", "r3_1"},
        {"r2_2", "r3_1"},
        {"r2_2", "r3_2"},
        {"r2_3", "r3_3"},
        {"r2_4", "r3_4"},
        {"r3_1", "r4_1"},
        {"r3_1", "r4_2"},
        {"r3_2", "r4_3"},
        {"r3_3", "r4_3"},
        {"r3_4", "r4_3"},
        {"r3_4", "r4_4"},
        {"r4_1", "r5_1"},
        {"r4_1", "r5_2"},
        {"r4_2", "r5_3"},
        {"r4_3", "r5_3"},
        {"r4_3", "r5_4"},
        {"r4_4", "r5_5"},
        {"r5_1", "r6_1"},
        {"r5_2", "r6_2"},
        {"r5_3", "r6_2"},
        {"r5_4", "r6_3"},
        {"r5_4", "r6_4"},
        {"r5_5", "r6_4"},
        {"r6_1", "r7_1"},
        {"r6_2", "r7_2"},
        {"r6_3", "r7_3"},
        {"r6_4", "r7_4"},
        {"r7_1", "boss"},
        {"r7_2", "boss"},
        {"r7_3", "boss"},
        {"r7_4", "boss"}
      ]
    }
  end

  defp deal(%{rooms: spaces, paths: paths, start: start}, rng) do
    counts = Enum.frequencies_by(spaces, &elem(&1, 2))

    unless counts[:dark] == length(@dark) and counts[:light] == length(@light) do
      raise ArgumentError, "expected eight dark slots and seven light slots in map layout"
    end

    {dark, rng} = RNG.shuffle(rng, @dark)
    {light, rng} = RNG.shuffle(rng, @light)

    {rooms, _pools} =
      Enum.map_reduce(spaces, %{dark: dark, light: light}, fn
        {key, row, back}, pools when back in [:dark, :light] ->
          [kind | rest] = Map.fetch!(pools, back)
          room = %Room{key: key, row: row, kind: kind, token: true, token_back: back}
          {room, Map.put(pools, back, rest)}

        {key, row, kind}, pools ->
          {%Room{key: key, row: row, kind: kind}, pools}
      end)

    map = RunMap.new(rooms, paths, start)
    validate_route!(map, rooms)
    {map, rng}
  end

  defp validate_route!(map, rooms) do
    reachable = MapSet.new([map.start | Enum.map(map.paths, &elem(&1, 1))])
    origins = MapSet.new(map.paths, &elem(&1, 0))

    unless match?(%Room{row: 0, kind: :combat, token: false}, RunMap.room!(map, map.start)) and
             Enum.count(rooms, &(&1.kind == :boss)) == 1 and
             Enum.all?(rooms, fn room ->
               room.key in reachable and room.kind == :boss == room.key not in origins
             end) do
      raise ArgumentError, "map layout must connect a printed starting encounter to one boss"
    end
  end
end
