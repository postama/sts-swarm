defmodule Spire.HitBonus do
  @moduledoc "A passive, owner-bound damage quantity applied before Weak/Vulnerable in a hit group."
  alias Spire.{Condition, Quantity}
  @enforce_keys [:condition, :amount]
  defstruct [:condition, :amount]
  @type t :: %__MODULE__{}

  def new(%Condition{} = condition, %Quantity{} = amount) do
    unless amount.unit == :damage, do: raise(ArgumentError, "hit bonus must be a damage quantity")
    %__MODULE__{condition: condition, amount: amount}
  end

  def bind_targets(bonus, bindings),
    do:
      new(
        Condition.bind_targets(bonus.condition, bindings),
        Quantity.bind_targets(bonus.amount, bindings)
      )

  def bind_context(bonus, context),
    do:
      new(
        Condition.bind_context(bonus.condition, context),
        Quantity.bind_context(bonus.amount, context)
      )

  def evaluate(bonus, state),
    do:
      if(Condition.evaluate(bonus.condition, state),
        do: Quantity.evaluate(bonus.amount, state),
        else: 0
      )

  def mechanics(bonus),
    do: %{
      op: :hit_bonus,
      condition: Condition.mechanics(bonus.condition),
      amount: Quantity.mechanics(bonus.amount)
    }
end
