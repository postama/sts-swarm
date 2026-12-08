defmodule Spire.Poison do
  @moduledoc "Shared thirty-token enemy pool and one selectable end-turn HP-loss ability."
  alias Spire.{Effect, Quantity, Resolver, State, Trigger}
  defstruct []
  @type t :: %__MODULE__{}
  @capacity 30
  def capacity, do: @capacity
  @trigger "@poison/proc"
  def proc, do: %__MODULE__{}
  def remaining(state), do: @capacity - Enum.sum(Map.values(state.poison))

  def count(state, target) do
    unless State.actor!(state, target).role == :enemy,
      do: raise(ArgumentError, "only enemies hold Poison")

    Map.get(state.poison, target, 0)
  end

  def rules,
    do: %{
      resource: :poison,
      capacity: Quantity.mechanics(Quantity.literal(:poison, @capacity)),
      scope: :all_enemies,
      scarce_area_allocation: :random_target_order,
      end_turn: mechanics(proc())
    }

  def mechanics(%__MODULE__{}),
    do: %{
      op: :proc_poison,
      resource: :poison,
      hp_per_token: Quantity.mechanics(Quantity.literal(:hp, 1)),
      consumes_tokens: false,
      ignores_block: true,
      targets: :all_poisoned_enemies
    }

  defp trigger, do: Trigger.new(:turn_end, proc())

  def apply(state, effect) do
    before = count(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    remaining = remaining(state)
    change = if State.actor!(state, effect.target).hp == 0, do: 0, else: min(amount, remaining)
    next = put(state, effect.target, before + change)

    {next,
     %{
       op: :apply_poison,
       target: effect.target,
       amount: amount,
       change: change,
       before_tokens: before,
       after_tokens: before + change,
       pool_remaining: remaining - change,
       ignored_defeated_target: State.actor!(state, effect.target).hp == 0
     }}
  end

  defp put(state, target, n) do
    pool = if n == 0, do: Map.delete(state.poison, target), else: Map.put(state.poison, target, n)
    triggers = Map.delete(state.reactions.triggers, @trigger)
    triggers = if map_size(pool) > 0, do: Map.put(triggers, @trigger, trigger()), else: triggers
    %{state | poison: pool, reactions: %{state.reactions | triggers: triggers}}
  end

  def clear_defeated(state, target),
    do: if(Map.has_key?(state.poison, target), do: put(state, target, 0), else: state)

  def cleared_tokens(state, target, after_actor, cleared) do
    n = Map.get(state.poison, target, 0)
    if after_actor.hp == 0 and n > 0, do: Map.put(cleared, :poison, n), else: cleared
  end

  def resolve(state) do
    effects =
      state.poison
      |> Enum.sort()
      |> Enum.map(fn {id, n} -> Effect.lose_hp(id, Quantity.literal(:hp, n)) end)

    {next, trace} = Resolver.resolve_batch(state, effects)
    {next, [%{op: :proc_poison, targets: Enum.map(effects, & &1.target)} | trace]}
  end

  def validate_state!(state) do
    unless is_map(state.poison) and
             Enum.all?(state.poison, fn {id, n} ->
               match?(%{role: :enemy, hp: hp} when hp > 0, Map.get(state.actors, id)) and
                 is_integer(n) and n in 1..@capacity
             end) and Enum.sum(Map.values(state.poison)) <= @capacity,
           do: raise(ArgumentError, "invalid shared Poison pool")

    expected = if map_size(state.poison) > 0, do: trigger(), else: nil

    unless Map.get(state.reactions.triggers, @trigger) == expected,
      do: raise(ArgumentError, "Poison pool and end-turn ability disagree")

    state
  end
end
