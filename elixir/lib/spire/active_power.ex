defmodule Spire.ActivePower do
  @moduledoc "Optional play-phase activation sharing the installed end-turn ability's usage budget."
  alias Spire.{Event, PowerChange, Quantity, Reactions, State}

  def remaining(state, owner, key) do
    entry = get_in(state.powers, [owner, key])

    if entry && entry.definition.active && entry.stacks > 0 do
      id = PowerChange.active_id(owner, key)
      max(0, entry.definition.active.max_per_turn - Map.get(state.reactions.turn_uses, id, 0))
    else
      0
    end
  end

  def available(state, owner) do
    if State.outcome(state) == :ongoing and is_nil(state.pending_choice) and
         state.reaction_continuations == [] and
         state.reactions.pending == [] do
      state.powers
      |> Map.get(owner, %{})
      |> Enum.filter(fn {key, entry} ->
        entry.definition.active && entry.stacks > 0 &&
          Reactions.activatable?(state, PowerChange.active_id(owner, key), event(owner))
      end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
    else
      []
    end
  end

  def activate(state, owner, key, options \\ []) do
    {queued, id} = reserve(state, owner, key)
    {next, trace} = Reactions.resolve(queued, id, options)
    {next, [%{op: :power_activated, owner: owner, power: key} | trace]}
  end

  def preview_transition(state, owner, key, options \\ []) do
    {queued, id} = reserve(state, owner, key)
    marker = %{op: :power_activated, owner: owner, power: key}

    case Reactions.preview_transition(queued, id, options) do
      {next, trace} -> {next, [marker | trace]}
      {:chance, next, trace, effect} -> {:chance, next, [marker | trace], effect}
    end
  end

  defp reserve(state, owner, key) do
    unless key in available(state, owner),
      do: raise(ArgumentError, "Power activation is unavailable")

    Reactions.activate(state, PowerChange.active_id(owner, key), event(owner))
  end

  defp event(owner), do: Event.new(:turn_end, owner, Quantity.literal(:count, 1))
end
