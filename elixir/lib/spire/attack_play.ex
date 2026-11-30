defmodule Spire.AttackPlay do
  @moduledoc "Tracks which physical card or non-card Attack owns a resolving body."
  alias Spire.{CardFilter, State}

  def enter(state, owner, copy, kind) do
    entry = %{owner: owner, copy: copy, kind: kind}
    %{state | play_stack: [entry | state.play_stack]}
  end

  def leave(%{play_stack: [%{owner: owner, copy: copy} | rest]} = state, owner, copy),
    do: %{state | play_stack: rest}

  def leave(%{play_stack: []} = state, _owner, _copy), do: state

  def leave(_state, _owner, _copy),
    do: raise(ArgumentError, "card and Attack windows must close in order")

  def active?(%{play_stack: [%{owner: owner, kind: :attack} | _]}, owner), do: true
  def active?(_state, _owner), do: false

  def validate_state!(state) do
    unless is_list(state.play_stack), do: raise(ArgumentError, "invalid card and Attack windows")

    for entry <- state.play_stack do
      unless map_size(entry) == 3 and State.actor!(state, entry.owner).role == :player and
               entry.kind in CardFilter.kinds() and valid_source?(state, entry),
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
