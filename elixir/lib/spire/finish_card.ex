defmodule Spire.FinishCard do
  @moduledoc "A queued card lifecycle boundary, retained in suspended free-play continuations."
  alias Spire.{CardFilter, CardPlay, CardRef, Catalog, Target}
  @enforce_keys [:owner, :card, :kind, :destination]
  defstruct [:owner, :card, :kind, :destination]
  @type t :: %__MODULE__{}
  def new(owner, card, kind, destination) do
    unless Target.valid?(owner) and CardRef.valid?(card) and kind in CardFilter.kinds() and
             destination in [:draw, :discard, :exhaust, :powers],
           do: raise(ArgumentError, "invalid card finish boundary")

    %__MODULE__{owner: owner, card: card, kind: kind, destination: destination}
  end

  def bind_targets(rule, bindings),
    do:
      new(
        Target.bind(rule.owner, bindings),
        CardRef.bind(rule.card, bindings),
        rule.kind,
        rule.destination
      )

  def mechanics(rule),
    do: %{
      op: :finish_card,
      owner: Target.mechanics(rule.owner),
      card: CardRef.mechanics(rule.card),
      kind: rule.kind,
      destination: rule.destination
    }

  def resolve(state, rule, catalog \\ nil),
    do:
      CardPlay.finish(state, rule.owner, rule.card, %{
        kind: rule.kind,
        destination: rule.destination,
        exhaust_destination:
          if(catalog,
            do: Catalog.card!(catalog, state, rule.card).exhaust_destination,
            else: :exhaust
          )
      })
end
