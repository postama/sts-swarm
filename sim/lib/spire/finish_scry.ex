defmodule Spire.FinishScry do
  @moduledoc "Returns only this Scry's remaining staged copies, including at immediate victory."
  alias Spire.{CardMove, CardRef, Reactions, State, Target}
  @enforce_keys [:owner, :cards]
  defstruct [:owner, :cards]
  @type t :: %__MODULE__{}
  def new(owner, cards) do
    unless Target.valid?(owner) and is_list(cards) and Enum.all?(cards, &CardRef.valid?/1) and
             length(Enum.uniq(cards)) == length(cards),
           do: raise(ArgumentError, "invalid Scry finish boundary")

    %__MODULE__{owner: owner, cards: cards}
  end

  def bind_targets(rule, bindings),
    do: new(Target.bind(rule.owner, bindings), Enum.map(rule.cards, &CardRef.bind(&1, bindings)))

  def mechanics(rule),
    do: %{
      op: :finish_scry_discards,
      owner: Target.mechanics(rule.owner),
      cards: Enum.map(rule.cards, &CardRef.mechanics/1)
    }

  def resolve(state, rule) do
    remaining = Enum.filter(rule.cards, &(&1 in State.zones!(state, rule.owner).scry))

    {state, trace, events} =
      Enum.reduce(remaining, {state, [], []}, fn copy, {state, trace, events} ->
        {next, result, facts} =
          CardMove.transition(state, CardMove.new(rule.owner, copy, :scry, :discard, :scry))

        {next, trace ++ [result], events ++ facts}
      end)

    state = if events == [], do: state, else: Reactions.record_window(state, events)
    {state, [%{op: :finish_scry_discards, owner: rule.owner, returned: remaining} | trace]}
  end
end
