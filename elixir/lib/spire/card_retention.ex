defmodule Spire.CardRetention do
  @moduledoc "A temporary Retain grant on one physical hand copy, lasting through end-turn discard."
  alias Spire.{CardRef, State, Target}
  @enforce_keys [:owner, :card]
  defstruct [:owner, :card]
  @type t :: %__MODULE__{owner: Target.t(), card: CardRef.t()}

  def new(owner, card) do
    unless Target.valid?(owner) and CardRef.valid?(card),
      do: raise(ArgumentError, "invalid card Retain grant")

    %__MODULE__{owner: owner, card: card}
  end

  def bind_targets(rule, bindings),
    do: new(Target.bind(rule.owner, bindings), CardRef.bind(rule.card, bindings))

  def mechanics(rule),
    do: %{
      op: :retain_card,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      expires: :end_turn_discard
    }

  def resolve(state, rule) do
    zones = State.zones!(state, rule.owner)
    unless rule.card in zones.hand, do: raise(ArgumentError, "Retain grant requires a hand copy")
    before = rule.card in zones.retain_grants
    grants = Enum.sort(Enum.uniq([rule.card | zones.retain_grants]))
    next = State.put_zones(state, rule.owner, %{zones | retain_grants: grants})
    {next, Map.merge(mechanics(rule), %{before: before, after: true})}
  end
end
