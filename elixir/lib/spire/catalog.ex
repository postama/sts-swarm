defmodule Spire.Catalog do
  @moduledoc "Definition registry and physical-copy mapping, with no behavior dispatch by key."
  alias Spire.Card
  @enforce_keys [:definitions, :copies]
  defstruct [:definitions, :copies]
  @type t :: %__MODULE__{}

  def new(definitions, copies) when is_list(definitions) and is_map(copies) do
    unless Enum.all?(definitions, &is_struct(&1, Card)),
      do: raise(ArgumentError, "expected card definitions")

    registry = Map.new(definitions, &{&1.key, &1})

    unless map_size(registry) == length(definitions),
      do: raise(ArgumentError, "duplicate card definition")

    Enum.each(definitions, fn card ->
      if not is_nil(card.upgrade) and Map.has_key?(registry, card.upgrade.key) and
           registry[card.upgrade.key] != card.upgrade,
         do: raise(ArgumentError, "registered upgrade differs from its definition")
    end)

    Enum.each(copies, fn {copy, key} ->
      unless is_binary(copy) and is_binary(key) and Map.has_key?(registry, key),
        do: raise(ArgumentError, "unknown definition or invalid physical-copy ID")
    end)

    %__MODULE__{definitions: registry, copies: copies}
  end

  def card!(%__MODULE__{} = catalog, copy),
    do: Map.fetch!(catalog.definitions, Map.fetch!(catalog.copies, copy))

  def upgrade_copy(%__MODULE__{} = catalog, copy) do
    upgraded = catalog |> card!(copy) |> Card.upgraded()

    unless Map.get(catalog.definitions, upgraded.key) == upgraded,
      do: raise(ArgumentError, "upgrade definition is not registered")

    %{catalog | copies: Map.put(catalog.copies, copy, upgraded.key)}
  end
end
