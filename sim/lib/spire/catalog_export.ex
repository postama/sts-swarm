defmodule Spire.CatalogExport do
  @moduledoc """
  Lossless, deterministic JSON export of the board-game content catalog for
  downstream runtimes (such as `rust/crates/spire_core`).

  Structs are tagged with `"$struct"` and tuples with `"$tuple"` so every AST
  node and pool entry round-trips without ambiguity. All map keys are sorted
  deterministically.
  """

  alias Spire.{Neow, RunDecks, RunEncounterDeck, RunMap}

  alias Spire.Content.BoardGame.{
    Cards,
    Encounters,
    Events,
    Maps,
    Monsters,
    Potions,
    Powers,
    Relics
  }

  @version 1
  @regions [:exordium, :city, :beyond]

  @doc "Assembles the complete board-game catalog snapshot as Elixir terms."
  def snapshot do
    encounters =
      Map.new(Encounters.keys(), fn key ->
        by_ascension =
          Map.new(0..13, fn ascension ->
            {Integer.to_string(ascension), Encounters.fetch!(key, ascension)}
          end)

        {key, by_ascension}
      end)

    event_pools =
      for region <- @regions, into: %{} do
        by_flags =
          for asc_high <- [false, true], colorless <- [false, true], into: %{} do
            ascension = if asc_high, do: 3, else: 0

            label =
              "#{if asc_high, do: "a3", else: "a0"}_#{if colorless, do: "colorless", else: "base"}"

            {label, Events.pool(region, ascension, colorless)}
          end

        {region, by_flags}
      end

    neow_cards = Neow.pool(true)

    ending_maps =
      Map.new(0..13, fn ascension ->
        {Integer.to_string(ascension), RunMap.ending(ascension)}
      end)

    %{
      version: @version,
      cards: Cards.all(),
      powers: Powers.all(),
      potions: Potions.all(),
      potion_physical_copies: Potions.physical_copies(),
      relics: Relics.all(),
      relic_decks: %{
        shared: Relics.deck_keys(:shared),
        boss: Relics.deck_keys(:boss)
      },
      monsters: Monsters.all(),
      encounters: encounters,
      enemy_pools: Encounters.pools(),
      encounter_decks: RunEncounterDeck.pools(),
      events: Events.all(),
      event_pools: event_pools,
      neow: %{
        pool_base: Neow.pool(false),
        pool_colorless: neow_cards,
        definitions: Map.new(neow_cards, &{&1, Neow.definition(&1)})
      },
      maps: %{
        standard_layouts: Maps.standard_layouts(),
        token_pools: Maps.token_pools(),
        ending: ending_maps
      },
      run_decks: RunDecks.pools()
    }
  end

  @doc "Encodes the board-game catalog snapshot as canonical sorted-key JSON."
  def encode(data \\ snapshot()) do
    data
    |> normalize()
    |> encode_sorted_json()
  end

  @doc "Writes the canonical catalog JSON to `path`, creating parent directories."
  def write!(path) when is_binary(path) do
    json = encode()
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, [json, "\n"])
    byte_size(json)
  end

  defp normalize(%_{} = struct) do
    name = struct.__struct__ |> Atom.to_string() |> String.trim_leading("Elixir.")

    struct
    |> Map.from_struct()
    |> Map.new(fn {key, value} -> {encode_key(key), normalize(value)} end)
    |> Map.put("$struct", name)
  end

  defp normalize(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {encode_key(key), normalize(value)} end)
  end

  defp normalize(tuple) when is_tuple(tuple) do
    %{"$tuple" => tuple |> Tuple.to_list() |> Enum.map(&normalize/1)}
  end

  defp normalize(list) when is_list(list), do: Enum.map(list, &normalize/1)
  defp normalize(value) when is_boolean(value) or is_nil(value), do: value
  defp normalize(value) when is_integer(value) or is_float(value) or is_binary(value), do: value
  defp normalize(atom) when is_atom(atom), do: Atom.to_string(atom)

  defp normalize(other) do
    raise ArgumentError, "unsupported term in catalog export: #{inspect(other)}"
  end

  defp encode_key(key) when is_binary(key), do: key
  defp encode_key(key) when is_atom(key), do: Atom.to_string(key)
  defp encode_key(key) when is_integer(key), do: Integer.to_string(key)

  defp encode_key(other) do
    raise ArgumentError, "unsupported map key in catalog export: #{inspect(other)}"
  end

  defp encode_sorted_json(value) do
    JSON.encode!(value, &encode_json/2)
  end

  defp encode_json(value, encoder) when is_map(value) do
    value
    |> Enum.sort_by(&elem(&1, 0))
    |> :json.encode_key_value_list(encoder)
  end

  defp encode_json(value, encoder), do: JSON.protocol_encode(value, encoder)
end
