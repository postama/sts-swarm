defmodule Spire.EnemyEffect do
  @moduledoc "One ordinary non-hit resource effect applied to a selected enemy set."
  alias Spire.{Effect, EnemySelection, Poison, Quantity, Resolver, RNG}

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
    :remove_vulnerable,
    :apply_poison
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

  def mechanics(rule) do
    effect = %{op: rule.op, amount: Quantity.mechanics(rule.amount)}

    effect =
      if rule.op == :apply_poison,
        do: Map.put(effect, :scarce_allocation, :random_target_order),
        else: effect

    %{
      op: :enemy_effect,
      selection: EnemySelection.mechanics(rule.selection),
      effect: effect
    }
  end

  def uncertain?(state, %{op: :apply_poison} = rule) do
    targets = EnemySelection.resolve(state, rule.selection)
    amount = Quantity.evaluate(rule.amount, state)
    remaining = Poison.remaining(state)
    length(targets) > 1 and remaining > 0 and amount * length(targets) > remaining
  end

  def uncertain?(_state, _rule), do: false

  def chance(state, rule),
    do:
      Map.merge(mechanics(rule), %{
        targets: EnemySelection.resolve(state, rule.selection),
        amount_per_target: Quantity.evaluate(rule.amount, state),
        pool_remaining: Poison.remaining(state)
      })

  def resolve(state, rule) do
    targets = EnemySelection.resolve(state, rule.selection)
    amount = Quantity.literal(rule.amount.unit, Quantity.evaluate(rule.amount, state))

    {targets, state, prefix} =
      if uncertain?(state, rule) do
        {order, rng} = RNG.shuffle(state.rng, targets)

        {order, %{state | rng: rng},
         [
           %{
             op: :allocate_poison,
             policy: :random_target_order,
             target_order: order,
             amount_per_target: Quantity.evaluate(amount, state),
             pool_remaining: Poison.remaining(state)
           }
         ]}
      else
        {targets, state, []}
      end

    effects = Enum.map(targets, &apply(Effect, rule.op, [&1, amount]))
    {next, results} = Resolver.resolve_batch(state, effects)
    {next, prefix ++ results}
  end
end
