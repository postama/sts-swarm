defmodule Spire.EnemyEffect do
  @moduledoc "One ordinary non-hit resource effect applied to a selected enemy set."
  alias Spire.{Effect, EnemySelection, Quantity, Resolver}

  @operations [
    :damage,
    :gain_block,
    :lose_block,
    :lose_hp,
    :heal,
    :gain_strength,
    :lose_strength,
    :apply_weak,
    :remove_weak,
    :apply_vulnerable,
    :remove_vulnerable
  ]
  @enforce_keys [:selection, :op, :amount]
  defstruct [:selection, :op, :amount]
  @type t :: %__MODULE__{}
  def operations, do: @operations

  def new(%EnemySelection{} = selection, op, %Quantity{} = amount) do
    unless op in @operations, do: raise(ArgumentError, "invalid enemy resource effect")
    _ = EnemySelection.mechanics(selection)
    # Reuse the atomic effect's unit validation rather than defining another unit table.
    try do
      _ = apply(Effect, op, ["member", amount])
    rescue
      FunctionClauseError -> raise ArgumentError, "enemy effect amount has incompatible units"
    end

    %__MODULE__{selection: selection, op: op, amount: amount}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        EnemySelection.bind_targets(rule.selection, bindings),
        rule.op,
        Quantity.bind_targets(rule.amount, bindings)
      )

  def bind(rule, amount), do: new(rule.selection, rule.op, Quantity.bind(rule.amount, amount))

  def bind_context(rule, context),
    do: new(rule.selection, rule.op, Quantity.bind_context(rule.amount, context))

  def mechanics(rule),
    do: %{
      op: :enemy_effect,
      selection: EnemySelection.mechanics(rule.selection),
      effect: %{op: rule.op, amount: Quantity.mechanics(rule.amount)}
    }

  def resolve(state, rule) do
    targets = EnemySelection.resolve(state, rule.selection)
    amount = Quantity.literal(rule.amount.unit, Quantity.evaluate(rule.amount, state))
    effects = Enum.map(targets, &apply(Effect, rule.op, [&1, amount]))
    Resolver.resolve_batch(state, effects)
  end
end
