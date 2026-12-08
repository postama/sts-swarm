defmodule Spire.ActivePower do
  @moduledoc "Optional play-phase activation sharing the installed end-turn ability's usage budget."
  alias Spire.{Event, PowerChange, Quantity, Reactions, State}

  def remaining(state, owner, key) do
    entry = get_in(state.powers, [owner, key])

    if entry && entry.definition.active && entry.stacks > 0 do
      id = PowerChange.active_id(owner, key)
      trigger = entry.definition.active

      [
        remaining_budget(trigger.max_per_turn, state.reactions.turn_uses, id),
        remaining_budget(trigger.max_per_combat, state.reactions.combat_uses, id)
      ]
      |> Enum.min()
    else
      0
    end
  end

  defp remaining_budget(nil, _uses, _id), do: :unbounded
  defp remaining_budget(limit, uses, id), do: max(0, limit - Map.get(uses, id, 0))

  def available(state, owner, timing \\ :turn_end) do
    if State.outcome(state) == :ongoing and is_nil(state.pending_choice) and
         state.reaction_continuations == [] and
         state.reactions.pending == [] do
      state.powers
      |> Map.get(owner, %{})
      |> Enum.filter(fn {key, entry} ->
        entry.definition.active && entry.definition.active.event == timing && entry.stacks > 0 &&
          Reactions.activatable?(state, PowerChange.active_id(owner, key), event(owner, timing))
      end)
      |> Enum.map(&elem(&1, 0))
      |> Enum.sort()
    else
      []
    end
  end

  def activate(state, owner, key, options \\ []) do
    {queued, id} = reserve(state, owner, key, options)
    {next, trace} = Reactions.resolve(queued, id, options)
    {next, [%{op: activation_op(options), owner: owner, power: key} | trace]}
  end

  def preview_transition(state, owner, key, options \\ []) do
    {queued, id} = reserve(state, owner, key, options)
    marker = %{op: activation_op(options), owner: owner, power: key}

    case Reactions.preview_transition(queued, id, options) do
      {next, trace} -> {next, [marker | trace]}
      {:chance, next, trace, effect} -> {:chance, next, [marker | trace], effect}
    end
  end

  defp reserve(state, owner, key, options) do
    timing = Keyword.get(options, :timing, :turn_end)

    unless key in available(state, owner, timing),
      do: raise(ArgumentError, "Power activation is unavailable")

    Reactions.activate(state, PowerChange.active_id(owner, key), event(owner, timing))
  end

  defp activation_op(options),
    do:
      if(Keyword.get(options, :timing) == :activate_item,
        do: :relic_activated,
        else: :power_activated
      )

  defp event(owner, timing), do: Event.new(timing, owner, Quantity.literal(:count, 1))
end
