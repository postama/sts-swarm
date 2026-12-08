defmodule Spire.HpLossCap do
  @moduledoc "A total HP-loss budget until the next player turn, including earlier loss this turn."
  alias Spire.{Quantity, State}
  @enforce_keys [:limit]
  defstruct [:limit]
  def new(%Quantity{unit: :hp} = limit), do: %__MODULE__{limit: limit}

  def mechanics(cap),
    do: %{
      op: :hp_loss_cap,
      limit: Quantity.mechanics(cap.limit),
      scope: :until_next_turn,
      accounts_for: :hp_lost_this_turn,
      reapplication: :tighten_remaining,
      protects: [:damage, :direct_hp_loss]
    }

  def apply(state, owner, cap, stacks) do
    actor = State.actor!(state, owner)
    unless actor.role == :player, do: raise(ArgumentError, "HP-loss budgets require a player")

    limit =
      cap.limit
      |> Quantity.bind_targets(%{self: owner})
      |> Quantity.bind_context(%{power_stacks: stacks})

    remaining = max(0, Quantity.evaluate(limit, state) - actor.hp_lost_this_turn)
    remaining = min(remaining, actor.hp_loss_cap_remaining || remaining)
    State.put_actor(state, owner, %{actor | hp_loss_cap_remaining: remaining})
  end
end
