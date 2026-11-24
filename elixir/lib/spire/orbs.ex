defmodule Spire.Orbs do
  @moduledoc "Orb definitions and the public choices required to resolve them."
  alias Spire.{
    ChooseEnemy,
    ChooseOption,
    Effect,
    EnemySelection,
    Program,
    Quantity,
    State,
    Target
  }

  @types [:dark, :frost, :lightning]
  @operations [:evoke_orb, :remove_orb, :orb_evoke]
  @enforce_keys [:op, :owner, :type, :count]
  defstruct [:op, :owner, :type, :count]

  @type t :: %__MODULE__{}
  def types, do: @types
  def operations, do: @operations

  def evoke(owner, count), do: new(:evoke_orb, owner, nil, count)

  def new(op, owner, type, count) do
    unless op in @operations and Target.valid?(owner) and
             if(op == :evoke_orb, do: is_nil(type), else: type in @types) and
             match?(%Quantity{unit: :count}, count),
           do: raise(ArgumentError, "invalid Orb rule")

    %__MODULE__{op: op, owner: owner, type: type, count: count}
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        count: Quantity.bind_targets(rule.count, bindings)
    }

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: rule.op,
      owner: Target.mechanics(rule.owner),
      orb: rule.type,
      count: Quantity.mechanics(rule.count)
    }

  def resolve(state, %{op: :evoke_orb, owner: owner, count: count}, catalog) do
    case Quantity.evaluate(count, state, catalog) do
      0 -> {state, [], Program.sequence([])}
      times -> {state, [], select(state, owner, &evoke_body(owner, &1, times))}
    end
  end

  def resolve(state, %{op: :remove_orb, owner: owner, type: type}, _catalog) do
    actor = owner!(state, owner)
    unless type in actor.orbs, do: raise(ArgumentError, "chosen Orb is absent")
    next = State.put_actor(state, owner, %{actor | orbs: List.delete(actor.orbs, type)})
    {next, [%{op: :remove_orb, owner: owner, orb: type}], Program.sequence([])}
  end

  def resolve(state, %{op: :orb_evoke, owner: owner, type: type}, _catalog) do
    {state, [%{op: :orb_evoke, owner: owner, orb: type}], effect(state, owner, type)}
  end

  defp owner!(state, owner) do
    case State.actor!(state, owner) do
      %{role: :player} = actor -> actor
      _ -> raise ArgumentError, "Orb owners must be players"
    end
  end

  defp select(state, owner, body) do
    case Enum.uniq(owner!(state, owner).orbs) do
      [] -> Program.sequence([])
      [type] -> body.(type)
      types -> ChooseOption.new(owner, Enum.map(types, body))
    end
  end

  defp evoke_body(owner, type, times) do
    count = Quantity.literal(:count, 1)

    Program.sequence([
      new(:remove_orb, owner, type, count),
      Program.repeat(Quantity.literal(:count, times), new(:orb_evoke, owner, type, count))
    ])
  end

  defp effect(_state, owner, :frost),
    do: Effect.gain_block(owner, Quantity.literal(:block, 1))

  defp effect(state, owner, :lightning),
    do: damage(state, owner, Quantity.literal(:damage, 2))

  defp effect(state, owner, :dark) do
    power_count = Quantity.resource(owner, :power_count)

    damage(
      state,
      owner,
      Quantity.add(Quantity.literal(:damage, 3), Quantity.as(:damage, power_count))
    )
  end

  defp damage(state, owner, amount) do
    case EnemySelection.resolve(state, EnemySelection.all()) do
      [] -> Program.sequence([])
      [target] -> Effect.damage(target, amount)
      _ -> ChooseEnemy.new(owner, :enemy, Effect.damage(Target.relative(:chosen_enemy), amount))
    end
  end
end
