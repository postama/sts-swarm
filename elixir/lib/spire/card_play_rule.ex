defmodule Spire.CardPlayRule do
  @moduledoc "Filtered Power rules for card cost, physical cleanup and consumption at card start."
  alias Spire.{CardFilter, Quantity}
  @enforce_keys [:filter]
  defstruct [:filter, cost: :unchanged, destination: :unchanged, consume: 0, copies: 0]
  @type t :: %__MODULE__{}

  def new(%CardFilter{} = filter, options \\ []) do
    rule = struct!(__MODULE__, Keyword.put(options, :filter, filter))
    validate!(rule)
  end

  def validate!(%__MODULE__{} = rule) do
    unless is_struct(rule.filter, CardFilter) and rule.cost in [:free, :unchanged] and
             rule.destination in [:unchanged, :exhaust] and is_integer(rule.consume) and
             rule.consume >= 0 and
             is_integer(rule.copies) and rule.copies >= 0 and
             (rule.copies == 0 or
                (rule.consume == 1 and rule.cost == :unchanged and rule.destination == :unchanged)) and
             (rule.cost != :unchanged or rule.destination != :unchanged or rule.copies > 0),
           do: raise(ArgumentError, "invalid card-play rule")

    _ = CardFilter.mechanics(rule.filter)
    rule
  end

  def mechanics(rule),
    do: %{
      filter: CardFilter.mechanics(rule.filter),
      cost: rule.cost,
      destination: rule.destination,
      consume: Quantity.mechanics(Quantity.literal(:count, rule.consume)),
      copies: Quantity.mechanics(Quantity.literal(:count, rule.copies)),
      consume_at: :card_start
    }

  def matching(state, owner, card) do
    state.powers
    |> Map.get(owner, %{})
    |> Enum.sort()
    |> Enum.flat_map(fn {key, entry} ->
      for rule <- entry.definition.card_rules,
          entry.stacks > 0,
          entry.stacks >= rule.consume,
          CardFilter.evaluate(rule.filter, card),
          do: {key, entry, rule}
    end)
  end

  def free?(state, owner, card),
    do: Enum.any?(matching(state, owner, card), fn {_, _, rule} -> rule.cost == :free end)

  def destination(state, owner, card) do
    if Enum.any?(matching(state, owner, card), fn {_, _, rule} -> rule.destination == :exhaust end),
       do: :exhaust,
       else: card.destination
  end
end
