defmodule Spire.CardCostGrant do
  @moduledoc "Per-copy free-cost or typed discount grants, expiring on departure or turn end."
  alias Spire.{CardRef, Quantity, State, Target}
  @enforce_keys [:owner, :card]
  defstruct [:owner, :card, amount: nil, scope: :card]
  @type t :: %__MODULE__{}

  def new(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid card cost grant")

    %__MODULE__{owner: owner, card: card}
  end

  def hand(owner) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid hand cost grant")
    %__MODULE__{owner: owner, card: nil, scope: :hand}
  end

  def discount(owner, card, %Quantity{unit: :energy} = amount),
    do: %{new(owner, card) | amount: amount}

  def discount_hand(owner, %Quantity{unit: :energy} = amount), do: %{hand(owner) | amount: amount}

  def discount_retained(owner, %Quantity{unit: :energy} = amount),
    do: %{hand(owner) | amount: amount, scope: :retained}

  def bind_targets(rule, bindings) do
    owner = Target.bind(rule.owner, bindings)

    %{
      rule
      | owner: owner,
        card: if(rule.card, do: CardRef.bind(rule.card, bindings), else: nil),
        amount: if(rule.amount, do: Quantity.bind_targets(rule.amount, bindings), else: nil)
    }
  end

  def bind(rule, amount),
    do: %{rule | amount: if(rule.amount, do: Quantity.bind(rule.amount, amount), else: nil)}

  def bind_context(rule, context),
    do: %{
      rule
      | amount: if(rule.amount, do: Quantity.bind_context(rule.amount, context), else: nil)
    }

  def mechanics(rule) do
    node = %{
      op: if(rule.amount, do: :discount_card_cost, else: :waive_card_cost),
      owner: Target.mechanics(rule.owner),
      scope: rule.scope,
      card: if(rule.card, do: CardRef.mechanics(rule.card), else: nil),
      expires: :leaving_hand_or_end_turn
    }

    if rule.amount,
      do: Map.merge(node, %{amount: Quantity.mechanics(rule.amount), applies_to: :fixed_costs}),
      else: node
  end

  def resolve(state, rule, options \\ []) do
    zones = State.zones!(state, rule.owner)

    copies =
      case rule.scope do
        :card -> [rule.card]
        :hand -> zones.hand
        :retained -> Enum.filter(zones.hand, &(&1 in zones.retained))
      end

    unless Enum.all?(copies, &(&1 in zones.hand)),
      do: raise(ArgumentError, "free-cost grants require held copies")

    if rule.amount do
      amount = Quantity.evaluate(rule.amount, state, Keyword.get(options, :catalog))

      grants =
        if amount == 0,
          do: zones.cost_discounts,
          else:
            Enum.reduce(
              copies,
              zones.cost_discounts,
              &Map.update(&2, &1, amount, fn old -> old + amount end)
            )

      next = State.put_zones(state, rule.owner, %{zones | cost_discounts: grants})

      {next,
       Map.merge(mechanics(rule), %{
         copies: copies,
         discount: amount,
         before: zones.cost_discounts,
         after: grants
       })}
    else
      grants = Enum.sort(Enum.uniq(zones.free_grants ++ copies))
      next = State.put_zones(state, rule.owner, %{zones | free_grants: grants})
      {next, Map.merge(mechanics(rule), %{copies: copies, granted: grants -- zones.free_grants})}
    end
  end
end
