defmodule Spire.CardBonus do
  @moduledoc "A typed passive bonus filtered by immutable traits of the card being played."
  alias Spire.{CardFilter, Quantity}
  @enforce_keys [:filter, :amount]
  defstruct [:filter, :amount]
  @type t :: %__MODULE__{}
  def new(%CardFilter{} = filter, %Quantity{unit: unit} = amount) when unit in [:damage, :block],
    do: %__MODULE__{filter: filter, amount: amount}

  def mechanics(bonus),
    do: %{filter: CardFilter.mechanics(bonus.filter), amount: Quantity.mechanics(bonus.amount)}
end
