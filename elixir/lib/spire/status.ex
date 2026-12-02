defmodule Spire.Status do
  @moduledoc "Ordinary bounded Strength, Weak and Vulnerable resources, shared across both sides."
  alias Spire.{Quantity, State}

  @caps %{strength: 8, weak: 3, vulnerable: 3}

  @operations %{
    gain_strength: {:strength, 1},
    lose_strength: {:strength, -1},
    apply_weak: {:weak, 1},
    remove_weak: {:weak, -1},
    apply_vulnerable: {:vulnerable, 1},
    remove_vulnerable: {:vulnerable, -1}
  }
  def caps, do: @caps
  def cap(resource), do: Map.fetch!(@caps, resource)
  def operations, do: Map.keys(@operations)

  def resolve(state, effect) do
    {resource, direction} = Map.fetch!(@operations, effect.op)

    unless effect.amount.unit == resource,
      do: raise(ArgumentError, "incompatible status quantity")

    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    old = Map.fetch!(before, resource)
    ignored = before.hp == 0 and direction > 0

    blocked =
      resource == :weak and direction > 0 and
        Spire.Power.blocks_gain?(state, effect.target, :weak)

    value =
      if ignored or blocked, do: old, else: min(cap(resource), max(0, old + direction * amount))

    after_actor = Map.put(before, resource, value)

    {State.put_actor(state, effect.target, after_actor),
     %{
       op: effect.op,
       target: effect.target,
       resource: resource,
       amount: amount,
       change: value - old,
       ignored_defeated_target: ignored,
       before: Map.from_struct(before),
       after: Map.from_struct(after_actor)
     }}
  end
end
