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
    unless is_struct(rule.filter, CardFilter) and valid_cost?(rule.cost) and
             rule.destination in [:unchanged, :exhaust] and valid_consumption?(rule.consume) and
             is_integer(rule.copies) and rule.copies >= 0 and
             (rule.copies == 0 or
                (rule.consume == 1 and rule.cost == :unchanged and rule.destination == :unchanged)) and
             (rule.cost != :unchanged or rule.destination != :unchanged or rule.copies > 0),
           do: raise(ArgumentError, "invalid card-play rule")

    _ = CardFilter.mechanics(rule.filter)
    rule
  end

  defp valid_cost?(%Quantity{unit: :energy}), do: true
  defp valid_cost?(cost), do: cost in [:free, :unchanged]

  defp valid_consumption?(:all), do: true
  defp valid_consumption?(consume), do: is_integer(consume) and consume >= 0

  def mechanics(rule),
    do: %{
      filter: CardFilter.mechanics(rule.filter),
      cost:
        if(is_struct(rule.cost, Quantity), do: Quantity.mechanics(rule.cost), else: rule.cost),
      destination: rule.destination,
      consume:
        if(rule.consume == :all,
          do: :all,
          else: Quantity.mechanics(Quantity.literal(:count, rule.consume))
        ),
      copies: Quantity.mechanics(Quantity.literal(:count, rule.copies)),
      consume_at: :card_start
    }

  def matching(state, owner, card) do
    Spire.PowerChange.sources(state, owner)
    |> Enum.flat_map(fn {key, entry} ->
      for rule <- entry.definition.card_rules,
          entry.stacks > 0,
          entry.stacks >= consumption(rule, entry),
          CardFilter.evaluate(rule.filter, card),
          do: {key, entry, rule}
    end)
  end

  def consumption(%__MODULE__{consume: :all}, entry), do: entry.stacks
  def consumption(%__MODULE__{consume: count}, _entry), do: count

  def cost(state, owner, card) do
    rules = matching(state, owner, card)

    replacements =
      for {_, entry, %{cost: %Quantity{} = cost}} <- rules do
        cost
        |> Quantity.bind_targets(%{self: owner})
        |> Quantity.bind_context(%{power_stacks: entry.stacks})
        |> Quantity.evaluate(state)
      end

    Enum.max(replacements, fn ->
      if Enum.any?(rules, fn {_, _, rule} -> rule.cost == :free end),
        do: :free,
        else: :unchanged
    end)
  end

  def destination(state, owner, card) do
    if Enum.any?(matching(state, owner, card), fn {_, _, rule} -> rule.destination == :exhaust end),
       do: :exhaust,
       else: card.destination
  end
end
