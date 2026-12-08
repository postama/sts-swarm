defmodule Spire.CardBonus do
  @moduledoc "A typed passive bonus filtered by immutable traits of the card being played."
  alias Spire.{CardFilter, Quantity}
  @enforce_keys [:filter, :amount]
  defstruct [:filter, :amount, cost_requirement: :any]
  @type t :: %__MODULE__{}
  def new(%CardFilter{} = filter, %Quantity{unit: unit} = amount, options \\ [])
      when unit in [:damage, :block] do
    requirement = Keyword.get(options, :cost_requirement, :any)

    unless requirement in [:any, :fixed_zero] and
             Keyword.keys(options) -- [:cost_requirement] == [],
           do: raise(ArgumentError, "invalid card bonus cost requirement")

    %__MODULE__{filter: filter, amount: amount, cost_requirement: requirement}
  end

  def mechanics(bonus),
    do: %{
      filter: CardFilter.mechanics(bonus.filter),
      amount: Quantity.mechanics(bonus.amount),
      cost_requirement: bonus.cost_requirement
    }
end
