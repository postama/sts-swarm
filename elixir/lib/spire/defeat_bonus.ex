defmodule Spire.DefeatBonus do
  @moduledoc "One ordinary player hit with an atomic self bonus conditional on that hit's defeat."
  alias Spire.{Condition, Effect, Hits, Program, Quantity, Resolver, State}
  @enforce_keys [:hit, :bonus, :condition]
  defstruct [:hit, :bonus, :condition]
  @type t :: %__MODULE__{}
  @bonuses [:gain_strength, :gain_block, :gain_energy, :gain_miracles, :heal]

  def new(source, target, damage, bonus, options \\ []) do
    unless Keyword.keys(options) -- [:condition] == [],
      do: raise(ArgumentError, "invalid defeat bonus options")

    from_hit(
      Program.hits(source, [target], [damage]),
      bonus,
      Keyword.get(options, :condition, Condition.all([]))
    )
  end

  def from_hit(
        %Program{
          op: :hits,
          arguments: [
            source,
            [_target],
            [_amount],
            %Quantity{unit: :count, expression: {:literal, 1}},
            :ordinary
          ]
        } = hit,
        %Effect{op: op, target: source} = bonus,
        %Condition{} = condition
      )
      when op in @bonuses do
    _ = Program.mechanics(hit)
    _ = Effect.mechanics(bonus)
    %__MODULE__{hit: hit, bonus: bonus, condition: condition}
  end

  def from_hit(_, _, _),
    do:
      raise(ArgumentError, "defeat bonuses require one ordinary hit and one atomic self benefit")

  def bind_targets(rule, bindings),
    do:
      from_hit(
        Program.bind_targets(rule.hit, bindings),
        Effect.bind_targets(rule.bonus, bindings),
        Condition.bind_targets(rule.condition, bindings)
      )

  def bind(rule, amount),
    do:
      from_hit(
        Program.bind(rule.hit, amount),
        Program.bind(rule.bonus, amount),
        Condition.bind(rule.condition, amount)
      )

  def bind_context(rule, context),
    do:
      from_hit(
        Program.bind_context(rule.hit, context),
        Program.bind_context(rule.bonus, context),
        Condition.bind_context(rule.condition, context)
      )

  def mechanics(rule),
    do: %{
      op: :on_hit_defeat,
      hit: Program.mechanics(rule.hit),
      bonus: Effect.mechanics(rule.bonus),
      eligibility: Condition.mechanics(rule.condition),
      eligibility_timing: :before_hit,
      reward_timing: :same_hit
    }

  def resolve(state, rule, options \\ []) do
    [source, [target], amounts, count, kind] = rule.hit.arguments

    unless State.actor!(state, source).role == :player and
             State.actor!(state, target).role == :enemy,
           do: raise(ArgumentError, "defeat bonus requires a player attacking an enemy")

    catalog = Keyword.get(options, :catalog)
    eligible = Condition.evaluate(rule.condition, state, catalog)

    {next, trace} =
      Hits.resolve(state, source, [target], amounts, count, Keyword.put(options, :kind, kind))

    defeated =
      Enum.any?(
        trace,
        &(Map.get(&1, :op) == :hit and Map.get(&1, :target) == target and
            Map.get(&1, :defeated, false))
      )

    marker = %{
      op: :hit_defeat_bonus,
      target: target,
      eligible: eligible,
      defeated: defeated,
      applied: eligible and defeated
    }

    if eligible and defeated do
      bonus = %{rule.bonus | amount: Quantity.bind_counts(rule.bonus.amount, next, catalog)}
      {done, result} = Resolver.resolve(next, bonus)
      {done, trace ++ [marker, result]}
    else
      {next, trace ++ [marker]}
    end
  end
end
