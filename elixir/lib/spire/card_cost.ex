defmodule Spire.CardCost do
  @moduledoc "Explicit chosen X cost alongside ordinary typed fixed-cost expressions."
  alias Spire.{Quantity, State}
  @enforce_keys [:minimum]
  defstruct [:minimum]
  @type t :: %__MODULE__{minimum: Quantity.t()}

  def x(minimum \\ 0) when is_integer(minimum) and minimum >= 0,
    do: %__MODULE__{minimum: Quantity.literal(:energy, minimum)}

  def bind_targets(%__MODULE__{} = cost, _bindings), do: cost
  def bind_targets(%Quantity{} = cost, bindings), do: Quantity.bind_targets(cost, bindings)
  def bind_play(%__MODULE__{} = cost, _context), do: cost
  def bind_play(%Quantity{} = cost, context), do: Quantity.bind_play(cost, context)

  def mechanics(%__MODULE__{minimum: minimum}),
    do: %{
      op: :x_cost,
      unit: :energy,
      minimum: Quantity.mechanics(minimum),
      maximum: :available_energy,
      free_play_x: Quantity.mechanics(Quantity.literal(:energy, 0)),
      discard_order: :after_fixed_costs
    }

  def mechanics(%Quantity{} = cost), do: Quantity.mechanics(cost)

  def choices(%__MODULE__{minimum: minimum}, state, owner) do
    low = Quantity.evaluate(minimum, state)
    high = State.actor!(state, owner).energy
    if low <= high, do: Enum.map(low..high, &{&1, &1}), else: []
  end

  def choices(%Quantity{} = cost, state, owner) do
    amount = Quantity.evaluate(cost, state)
    if amount <= State.actor!(state, owner).energy, do: [{nil, amount}], else: []
  end

  def payment(%__MODULE__{}, chosen), do: Quantity.literal(:energy, chosen)
  def payment(%Quantity{} = cost, nil), do: cost

  # Preserve the reference's X-after-fixed discard ordering without encoding X as negative energy.
  def sort_key(%__MODULE__{}, _state), do: {0, 0}
  def sort_key(%Quantity{} = cost, state), do: {1, Quantity.evaluate(cost, state)}
end
