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

  @doc "Resolves a state-local instance before falling back to the immutable catalog."
  def card!(%__MODULE__{} = catalog, state, copy) do
    case Map.fetch(state.card_instances, copy) do
      {:ok, %Card{} = card} ->
        if Map.has_key?(catalog.copies, copy),
          do: raise(ArgumentError, "local card instance shadows a catalog copy")

        card

      :error ->
        card!(catalog, copy)

      _ ->
        raise ArgumentError, "invalid local card definition"
    end
  end

  def put_instance(state, %__MODULE__{} = catalog, copy, %Card{} = card) when is_binary(copy) do
    if Map.has_key?(catalog.copies, copy) or Map.has_key?(state.card_instances, copy),
      do: raise(ArgumentError, "card instance ID is already registered")

    validate_card!(card)
    %{state | card_instances: Map.put(state.card_instances, copy, card)}
  end

  @doc "Allocates a deterministic, collision-free ID without advancing gameplay RNG."
  def instantiate(state, %__MODULE__{} = catalog, %Card{} = card) do
    _ = validate_instances!(state, catalog)
    allocate(state, catalog, card, state.next_card_instance)
  end

  defp allocate(state, catalog, card, index) do
    copy = "@instance/" <> Integer.to_string(index)

    if Map.has_key?(catalog.copies, copy) or Map.has_key?(state.card_instances, copy) do
      allocate(state, catalog, card, index + 1)
    else
      next = put_instance(state, catalog, copy, card)
      {%{next | next_card_instance: index + 1}, copy}
    end
  end

  def validate_instances!(state, catalog \\ nil) do
    unless is_map(state.card_instances) and is_integer(state.next_card_instance) and
             state.next_card_instance > 0,
           do: raise(ArgumentError, "invalid local card instance storage")

    for {copy, card} <- state.card_instances do
      unless is_binary(copy), do: raise(ArgumentError, "invalid card instance ID")

      if catalog && Map.has_key?(catalog.copies, copy),
        do: raise(ArgumentError, "local card instance shadows a catalog copy")

      validate_card!(card)
    end

    state
  end

  @doc false
  def validate_card!(%Card{} = card) do
    options = card |> Map.from_struct() |> Map.drop([:key, :cost, :kind, :body]) |> Map.to_list()

    unless Card.new(card.key, card.cost, card.kind, card.body, options) == card,
      do: raise(ArgumentError, "local card definition must be normalized")

    :ok
  end

  def validate_card!(_), do: raise(ArgumentError, "invalid local card definition")

  def upgrade_copy(%__MODULE__{} = catalog, copy) do
    upgraded = catalog |> card!(copy) |> Card.upgraded()
    definitions = Map.put_new(catalog.definitions, upgraded.key, upgraded)

    unless Map.fetch!(definitions, upgraded.key) == upgraded,
      do: raise(ArgumentError, "registered upgrade differs from its definition")

    %{catalog | definitions: definitions, copies: Map.put(catalog.copies, copy, upgraded.key)}
  end
end
