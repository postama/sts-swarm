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

    Enum.each(copies, fn {copy, key} ->
      unless is_binary(copy) and is_binary(key) and Map.has_key?(registry, key),
        do: raise(ArgumentError, "unknown definition or invalid physical-copy ID")
    end)

    %__MODULE__{definitions: registry, copies: copies}
  end

  def card!(%__MODULE__{} = catalog, copy),
    do: Map.fetch!(catalog.definitions, Map.fetch!(catalog.copies, copy))
end
