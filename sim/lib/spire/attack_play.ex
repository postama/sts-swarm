defmodule Spire.AttackPlay do
  @moduledoc "Tracks which physical card or non-card Attack owns a resolving body."
  alias Spire.{CardFilter, Effect, Power, Quantity, Reactions, State, Trigger}

  def enter(state, owner, copy, kind) do
    entry = %{owner: owner, copy: copy, kind: kind, retaliations: %{}}
    %{state | play_stack: [entry | state.play_stack]}
  end

  def leave(%{play_stack: [%{owner: owner, copy: copy} = entry | rest]} = state, owner, copy) do
    state = %{state | play_stack: rest}

    if State.outcome(state) == :ongoing do
      Enum.reduce(Enum.sort(entry.retaliations), state, fn {_target, amount}, current ->
        body = Effect.damage(owner, Quantity.literal(:damage, amount))

        {next, _} =
          Reactions.schedule(current, Trigger.new(:attack_played, body, actor: owner, card: copy))

        next
      end)
    else
      state
    end
  end

  def leave(%{play_stack: []} = state, _owner, _copy), do: state

  def leave(_state, _owner, _copy),
    do: raise(ArgumentError, "card and Attack windows must close in order")

  def active?(%{play_stack: [%{owner: owner, kind: :attack} | _]}, owner), do: true
  def active?(_state, _owner), do: false

  def target(
        %{play_stack: [%{owner: owner, kind: :attack} = entry | rest]} = state,
        owner,
        targets
      ) do
    retaliations =
      Enum.reduce(targets, entry.retaliations, fn id, recorded ->
        if match?(%{role: :enemy, hp: hp} when hp > 0, state.actors[id]) do
          amount = Power.attack_retaliation(state, id)
          if amount > 0, do: Map.put_new(recorded, id, amount), else: recorded
        else
          recorded
        end
      end)

    %{state | play_stack: [%{entry | retaliations: retaliations} | rest]}
  end

  def target(state, _owner, _targets), do: state

  def validate_state!(state) do
    unless is_list(state.play_stack), do: raise(ArgumentError, "invalid card and Attack windows")

    for entry <- state.play_stack do
      unless map_size(entry) == 4 and State.actor!(state, entry.owner).role == :player and
               entry.kind in CardFilter.kinds() and valid_source?(state, entry) and
               is_map(entry.retaliations) and
               Enum.all?(entry.retaliations, fn {id, amount} ->
                 match?(%{role: :enemy}, state.actors[id]) and is_integer(amount) and amount > 0
               end),
             do: raise(ArgumentError, "invalid card and Attack window")
    end

    state
  end

  defp valid_source?(_state, %{copy: nil, kind: :attack}), do: true

  defp valid_source?(state, %{owner: owner, copy: copy, kind: kind}),
    do:
      match?(
        %{owner: ^owner, card: %{kind: ^kind}, entered: true},
        state.card_play_snapshots[copy]
      )
end
