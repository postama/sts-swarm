defmodule Spire.Resolver do
  @moduledoc "Exact atomic resolution and its consequences use a single execution path."
  alias Spire.{Effect, Quantity, State}

  @doc "Resolves unmodified damage; hit modifiers and triggers are separate pending mechanics."
  def resolve(%State{} = state, %Effect{op: :damage, amount: %Quantity{unit: :damage}} = effect) do
    before = State.actor!(state, effect.target)
    amount = Quantity.evaluate(effect.amount, state)
    blocked = min(before.block, amount)
    hp_lost = min(before.hp, amount - blocked)
    after_actor = %{before | block: before.block - blocked, hp: before.hp - hp_lost}
    state = State.put_actor(state, effect.target, after_actor)

    consequence = %{
      op: :damage,
      target: effect.target,
      amount: amount,
      block_consumed: blocked,
      hp_lost: hp_lost,
      defeated: before.hp > 0 and after_actor.hp == 0,
      before: Map.from_struct(before),
      after: Map.from_struct(after_actor)
    }

    {state, consequence}
  end

  @doc "For the current deterministic resource operations, preview is exact execution on immutable state."
  def preview(%State{} = state, %Effect{} = effect) do
    {_state, consequence} = resolve(state, effect)
    consequence
  end
end
