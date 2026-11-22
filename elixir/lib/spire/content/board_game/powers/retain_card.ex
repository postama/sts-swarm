defmodule Spire.Content.BoardGame.Powers.RetainCard do
  @moduledoc "Well-Laid Plans optional Retain; Python/imported text, fresh printed check pending."
  alias Spire.{
    CardFilter,
    CardRef,
    CardRetention,
    ChooseCards,
    Condition,
    Power,
    Quantity,
    Target,
    Trigger
  }

  def definition do
    own = Target.relative(:self)
    chosen = CardRef.relative(:chosen)

    body =
      ChooseCards.new(
        own,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.power(:stacks),
        CardRetention.new(own, chosen),
        filter: CardFilter.negate(CardFilter.flag(:retain)),
        condition: Condition.negate(Condition.card_retention_granted(own, chosen))
      )

    Power.new("RetainCard", [Trigger.new(:turn_end, body, actor: own)])
  end
end
