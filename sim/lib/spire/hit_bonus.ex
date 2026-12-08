defmodule Spire.HitBonus do
  @moduledoc "A passive damage quantity applied before Weak/Vulnerable in a hit group."
  alias Spire.{Condition, Quantity}
  @enforce_keys [:condition, :amount]
  defstruct [:condition, :amount, applies_to: :all_hits, binding: :owner]
  @type t :: %__MODULE__{}

  def new(%Condition{} = condition, %Quantity{} = amount, options \\ []) do
    unless amount.unit == :damage, do: raise(ArgumentError, "hit bonus must be a damage quantity")
    applies_to = Keyword.get(options, :applies_to, :all_hits)
    binding = Keyword.get(options, :binding, :owner)

    unless Keyword.keys(options) -- [:applies_to, :binding] == [] and
             applies_to in [:all_hits, :shiv_token] and binding in [:owner, :target],
           do: raise(ArgumentError, "unknown hit bonus scope")

    %__MODULE__{condition: condition, amount: amount, applies_to: applies_to, binding: binding}
  end

  def bind_targets(bonus, bindings),
    do:
      new(
        Condition.bind_targets(bonus.condition, bindings),
        Quantity.bind_targets(bonus.amount, bindings),
        applies_to: bonus.applies_to,
        binding: bonus.binding
      )

  def bind_context(bonus, context),
    do:
      new(
        Condition.bind_context(bonus.condition, context),
        Quantity.bind_context(bonus.amount, context),
        applies_to: bonus.applies_to,
        binding: bonus.binding
      )

  def evaluate(bonus, state),
    do:
      if(Condition.evaluate(bonus.condition, state),
        do: Quantity.evaluate(bonus.amount, state),
        else: 0
      )

  def mechanics(bonus) do
    body = %{
      op: :hit_bonus,
      applies_to: bonus.applies_to,
      condition: Condition.mechanics(bonus.condition),
      amount: Quantity.mechanics(bonus.amount)
    }

    if bonus.binding == :owner, do: body, else: Map.put(body, :binding, bonus.binding)
  end
end
