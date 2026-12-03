defmodule Spire.RunMap do
  @moduledoc "Immutable room topology and public projection for a single Act."
  alias Spire.RNG

  defmodule Room do
    @moduledoc "A room and the token placed on its printed space."
    @enforce_keys [:key, :row, :kind]
    defstruct [:key, :row, :kind, :token_back, token: false, burning: false]
  end

  @enforce_keys [:rooms, :paths, :start]
  defstruct [:rooms, :paths, :start]

  @kinds [:combat, :elite, :event, :campfire, :treasure, :shop, :boss]

  def new(rooms, paths, start) when is_list(rooms) and is_list(paths) do
    index = Map.new(rooms, fn %Room{key: key} = room -> {key, room} end)

    unless map_size(index) == length(rooms) and Map.has_key?(index, start) and
             Enum.all?(rooms, &valid_room?/1) and Enum.uniq(paths) == paths and
             Enum.all?(paths, &valid_path?(&1, index)) do
      raise ArgumentError, "invalid run map"
    end

    %__MODULE__{rooms: index, paths: paths, start: start}
  end

  def room!(map, key), do: Map.fetch!(map.rooms, key)

  def exits(map, origin), do: for({^origin, destination} <- map.paths, do: destination)

  def above(map, origin) do
    row = room!(map, origin).row

    map.rooms
    |> Map.values()
    |> Enum.filter(&(&1.row > row))
    |> Enum.sort_by(&{&1.row, &1.key})
    |> Enum.map(& &1.key)
  end

  def observe(map, visited, hide_tokens?) do
    rooms =
      map.rooms
      |> Map.values()
      |> Enum.sort_by(&{&1.row, &1.key})
      |> Enum.map(fn room ->
        public = Map.take(room, [:key, :row, :kind, :burning, :token_back])

        if hide_tokens? and room.token and room.key not in visited,
          do: %{public | kind: nil, burning: nil},
          else: public
      end)

    %{start: map.start, rooms: rooms, paths: map.paths}
  end

  def ending(ascension) when ascension in 0..13 do
    route = [{"act4_rest", :campfire}, {"act4_shop", :shop}]
    guardians = if ascension >= 11, do: [{"act4_guardians", :elite}], else: []
    route = route ++ guardians ++ [{"act4_heart", :boss}]

    rooms =
      Enum.with_index(route, fn {key, kind}, row -> %Room{key: key, row: row, kind: kind} end)

    keys = Enum.map(rooms, & &1.key)
    new(rooms, Enum.zip(keys, tl(keys)), hd(keys))
  end

  def clear_burning_elites(map) do
    rooms =
      Map.new(map.rooms, fn
        {key, %{burning: true, token: true} = room} ->
          {key, %{room | kind: :combat, burning: false}}

        {key, room} ->
          {key, %{room | burning: false}}
      end)

    %{map | rooms: rooms}
  end

  def mark_burning_elite(map, rng) do
    rooms = Map.values(map.rooms)

    candidates =
      rooms
      |> Enum.filter(&(&1.kind == :combat and &1.token and &1.token_back != :light))
      |> Enum.sort_by(& &1.key)

    if candidates == [] or Enum.any?(rooms, & &1.burning) do
      {map, rng}
    else
      {value, rng} = RNG.random(rng)
      room = Enum.fetch!(candidates, trunc(value * length(candidates)))
      {%{map | rooms: Map.put(map.rooms, room.key, %{room | kind: :elite, burning: true})}, rng}
    end
  end

  defp valid_room?(%Room{key: key, row: row, kind: kind, token: token, burning: burning} = room) do
    is_binary(key) and key != "" and is_integer(row) and row >= 0 and kind in @kinds and
      is_boolean(token) and room.token_back in [nil, :dark, :light] and
      (token or is_nil(room.token_back)) and is_boolean(burning) and
      (not burning or kind == :elite)
  end

  defp valid_path?({from, to}, index) do
    case {Map.get(index, from), Map.get(index, to)} do
      {%Room{row: lower}, %Room{row: upper}} -> upper == lower + 1
      _ -> false
    end
  end

  defp valid_path?(_, _), do: false
end
