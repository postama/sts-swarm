defmodule Spire.RunItemHandoff do
  @moduledoc "Suspends combat for an item decision resolved against the run inventory."
  alias Spire.{RunItemEffect, Target}
  @enforce_keys [:owner, :effect]
  defstruct [:owner, :effect, suspended_frames: 0]

  def new(owner, %RunItemEffect{op: :courier} = effect) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid run item owner")
    %__MODULE__{owner: owner, effect: effect}
  end

  def bind_targets(rule, bindings), do: new(Target.bind(rule.owner, bindings), rule.effect)

  def mechanics(rule),
    do: %{
      op: :run_item_handoff,
      owner: Target.mechanics(rule.owner),
      effect: RunItemEffect.mechanics(rule.effect)
    }

  def suspend(state, rule) do
    if state.run_item_request, do: raise(ArgumentError, "a run item request is already open")
    {%{state | run_item_request: rule}, %{op: :run_item_requested, request: mechanics(rule)}}
  end
end
