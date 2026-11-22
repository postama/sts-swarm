defmodule Spire.CardCostGrant do
  @moduledoc "A free-cost grant to one physical hand copy or the current hand, expiring on departure or turn end."
  alias Spire.{CardRef, State, Target}
  @enforce_keys [:owner, :card]
  defstruct [:owner, :card]
  @type t :: %__MODULE__{}

  def new(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid card cost grant")

    %__MODULE__{owner: owner, card: card}
  end

  def hand(owner) do
    unless Target.valid?(owner), do: raise(ArgumentError, "invalid hand cost grant")
    %__MODULE__{owner: owner, card: nil}
  end

  def bind_targets(rule, bindings) do
    owner = Target.bind(rule.owner, bindings)
    if is_nil(rule.card), do: hand(owner), else: new(owner, CardRef.bind(rule.card, bindings))
  end

  def mechanics(rule),
    do: %{
      op: :waive_card_cost,
      owner: Target.mechanics(rule.owner),
      scope: if(is_nil(rule.card), do: :hand, else: :card),
      card: if(rule.card, do: CardRef.mechanics(rule.card), else: nil),
      expires: :leaving_hand_or_end_turn
    }

  def resolve(state, rule) do
    zones = State.zones!(state, rule.owner)
    copies = if is_nil(rule.card), do: zones.hand, else: [rule.card]

    unless Enum.all?(copies, &(&1 in zones.hand)),
      do: raise(ArgumentError, "free-cost grants require held copies")

    grants = Enum.sort(Enum.uniq(zones.free_grants ++ copies))
    next = State.put_zones(state, rule.owner, %{zones | free_grants: grants})
    {next, Map.merge(mechanics(rule), %{copies: copies, granted: grants -- zones.free_grants})}
  end
end
