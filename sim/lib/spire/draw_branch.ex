defmodule Spire.DrawBranch do
  @moduledoc "Draws one card, then branches on its immutable traits rather than the resulting hand."
  alias Spire.{CardRef, CardFilter, Catalog, Effect, Program, Quantity, Target}
  @enforce_keys [:owner, :filter, :matched, :unmatched]
  defstruct [:owner, :filter, :matched, :unmatched]
  @type t :: %__MODULE__{}

  def new(owner, %CardFilter{} = filter, matched, unmatched \\ Program.sequence([])) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid draw-branch owner")
    _ = Program.mechanics(matched)
    _ = Program.mechanics(unmatched)
    %__MODULE__{owner: owner, filter: filter, matched: matched, unmatched: unmatched}
  end

  def bind_targets(rule, bindings),
    do: %{
      rule
      | owner: Target.bind(rule.owner, bindings),
        matched:
          Program.bind_targets(
            rule.matched,
            Map.put(bindings, :drawn_card, CardRef.relative(:drawn))
          ),
        unmatched: Program.bind_targets(rule.unmatched, bindings)
    }

  def bind(rule, amount),
    do: %{
      rule
      | matched: Program.bind(rule.matched, amount),
        unmatched: Program.bind(rule.unmatched, amount)
    }

  def bind_context(rule, context),
    do: %{
      rule
      | matched: Program.bind_context(rule.matched, context),
        unmatched: Program.bind_context(rule.unmatched, context)
    }

  def mechanics(rule),
    do: %{
      op: :draw_branch,
      owner: Target.mechanics(rule.owner),
      count: Quantity.mechanics(Quantity.literal(:count, 1)),
      filter: CardFilter.mechanics(rule.filter),
      matched: Program.mechanics(rule.matched),
      unmatched: Program.mechanics(rule.unmatched),
      examines: :actually_drawn_card,
      matched_card_binding: :drawn,
      timing: :after_mandatory_draw_callback
    }

  def draw_effect(rule), do: Effect.draw(rule.owner, Quantity.literal(:count, 1))

  def branch(rule, results, %Catalog{} = catalog, state) do
    copy =
      Enum.find_value(results, fn result ->
        Enum.find(
          result.cards,
          &CardFilter.evaluate(rule.filter, Catalog.card!(catalog, state, &1))
        )
      end)

    if copy,
      do: {Program.bind_targets(rule.matched, %{drawn_card: copy}), true},
      else: {rule.unmatched, false}
  end
end
