defmodule Spire.CardCost do
  @moduledoc "Explicit chosen X cost alongside ordinary typed fixed-cost expressions."
  alias Spire.{Catalog, Effect, Quantity, Resolver, State}
  @enforce_keys [:minimum]
  defstruct [:minimum, :forced, waived: false]
  @type t :: %__MODULE__{minimum: Quantity.t()}

  def x(minimum \\ 0) when is_integer(minimum) and minimum >= 0,
    do: %__MODULE__{minimum: Quantity.literal(:energy, minimum)}

  def bind_targets(%__MODULE__{} = cost, _bindings), do: cost
  def bind_targets(%Quantity{} = cost, bindings), do: Quantity.bind_targets(cost, bindings)
  def bind_play(%__MODULE__{} = cost, _context), do: cost
  def bind_play(%Quantity{} = cost, context), do: Quantity.bind_play(cost, context)

  def bind_counts(%__MODULE__{} = cost, _state, _catalog), do: cost

  def bind_counts(%Quantity{} = cost, state, catalog),
    do: Quantity.bind_counts(cost, state, catalog)

  def mechanics(%__MODULE__{minimum: minimum, waived: waived}),
    do: %{
      op: :x_cost,
      unit: :energy,
      waived: waived,
      minimum: Quantity.mechanics(minimum),
      maximum: :available_energy_and_miracles,
      free_play_x: Quantity.mechanics(Quantity.literal(:energy, 0)),
      discard_order: %{op: :fixed_sort_key, key: Quantity.mechanics(Quantity.literal(:count, 11))}
    }

  def mechanics(%Quantity{} = cost), do: Quantity.mechanics(cost)

  def choices(%__MODULE__{waived: true}, _state, _owner), do: [{0, 0}]

  def choices(%__MODULE__{forced: amount}, state, owner) when is_integer(amount),
    do: if(amount <= available(state, owner), do: [{amount, amount}], else: [])

  def choices(%__MODULE__{minimum: minimum}, state, owner) do
    low = Quantity.evaluate(minimum, state)
    high = available(state, owner)
    if low <= high, do: Enum.map(low..high, &{&1, &1}), else: []
  end

  def choices(%Quantity{} = cost, state, owner) do
    amount = Quantity.evaluate(cost, state)
    if amount <= available(state, owner), do: [{nil, amount}], else: []
  end

  @doc "Uses the same filtered Power rules for legality and execution; a waived X card has X zero."
  def effective(cost, state, owner, card, copy \\ nil) do
    replacement = Spire.CardPlayRule.cost(state, owner, card)

    cond do
      is_integer(replacement) and is_struct(cost, __MODULE__) -> %{cost | forced: replacement}
      is_integer(replacement) -> Quantity.literal(:energy, replacement)
      replacement == :free or copy in State.zones!(state, owner).free_grants -> waive(cost)
      true -> discounted(cost, state, owner, copy)
    end
  end

  defp waive(%__MODULE__{}), do: %{x() | waived: true}
  defp waive(%Quantity{}), do: Quantity.literal(:energy, 0)

  @doc "Fixed-cost reductions do not change the choices of an X card."
  def discounted(%__MODULE__{} = cost, _state, _owner, _copy), do: cost

  def discounted(%Quantity{} = cost, state, owner, copy) do
    discount = Map.get(State.zones!(state, owner).cost_discounts, copy, 0)
    if discount == 0, do: cost, else: Quantity.subtract(cost, Quantity.literal(:energy, discount))
  end

  def available(state, owner) do
    actor = State.actor!(state, owner)
    actor.energy + actor.miracles
  end

  @doc "Pays ordinary Energy first, then Miracles directly, without exceeding the Energy track."
  def pay(state, owner, %Quantity{unit: :energy} = cost) do
    amount = Quantity.evaluate(cost, state)

    unless amount <= available(state, owner),
      do: raise(ArgumentError, "insufficient card payment")

    energy = min(amount, State.actor!(state, owner).energy)

    {next, trace} =
      Resolver.resolve(state, Effect.spend_energy(owner, Quantity.literal(:energy, energy)))

    if amount > energy do
      {done, tokens} =
        Resolver.resolve(
          next,
          Effect.spend_miracles(owner, Quantity.literal(:count, amount - energy))
        )

      {done, [trace, tokens]}
    else
      {next, [trace]}
    end
  end

  def payment(%__MODULE__{}, chosen), do: Quantity.literal(:energy, chosen)
  def payment(%Quantity{} = cost, nil), do: cost

  def play_context(state, owner, copy) do
    %{
      retained_last_turn: if(copy in State.zones!(state, owner).retained, do: 1, else: 0),
      x_energy: 0,
      fixed_zero: false,
      manual_play: 0
    }
  end

  # Python maps its X sentinel to 10 - (-1) for ordering, without negative Energy.
  defp sort_key(%__MODULE__{waived: true}, _state, _catalog), do: 0
  defp sort_key(%__MODULE__{forced: cost}, _state, _catalog) when is_integer(cost), do: cost
  defp sort_key(%__MODULE__{}, _state, _catalog), do: 11
  defp sort_key(%Quantity{} = cost, state, catalog), do: Quantity.evaluate(cost, state, catalog)

  def order_copies(copies, state, catalog, owner) do
    Enum.sort_by(
      copies,
      fn copy ->
        card = Catalog.card!(catalog, state, copy)

        card.cost
        |> bind_targets(%{self: owner, target: owner, source_card: copy})
        |> bind_play(play_context(state, owner, copy))
        |> effective(state, owner, card, copy)
        |> sort_key(state, catalog)
      end,
      :desc
    )
  end
end
