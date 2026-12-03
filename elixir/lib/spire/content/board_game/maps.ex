defmodule Spire.Content.BoardGame.Maps do
  @moduledoc """
  Seeded Act I–III map setup for supplied layouts.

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

  @doc "Selects a layout per Act and deals fresh pools of map tokens."
  def generate(seed, layouts) do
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
