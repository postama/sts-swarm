defmodule Spire.PotionReward do
  @moduledoc "Reveals physical potions from the shared hidden reward deck."
  alias Spire.{PotionInventory, Quantity, Target}
  @enforce_keys [:owner, :count]
  defstruct [:owner, :count]

  def new(owner, %Quantity{unit: :count} = count) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid potion recipient")
    %__MODULE__{owner: owner, count: count}
  end

  def bind_targets(rule, bindings),
    do: new(Target.bind(rule.owner, bindings), Quantity.bind_targets(rule.count, bindings))

  def bind(rule, amount), do: %{rule | count: Quantity.bind(rule.count, amount)}
  def bind_context(rule, context), do: %{rule | count: Quantity.bind_context(rule.count, context)}

  def mechanics(rule),
    do: %{
      op: :offer_potions,
      owner: Target.mechanics(rule.owner),
      count: Quantity.mechanics(rule.count),
      from: :hidden_potion_deck
    }

  def resolve(state, rule, mode) do
    count = Quantity.evaluate(rule.count, state, mode.catalog)
    available = PotionInventory.offerable_count(state, rule.owner, count)

    if mode.preview and available > 0,
      do: {:chance, Map.put(mechanics(rule), :offer_count, available)},
      else: PotionInventory.offer(state, rule.owner, available)
  end
end
