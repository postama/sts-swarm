defmodule Spire.Content.BoardGame.Relics.RunicPyramid do
  @moduledoc false
  alias Spire.{
    CardFilter,
    CardRef,
    CardRetention,
    ChooseCards,
    Condition,
    Power,
    PowerChange,
    Quantity,
    Relic,
    Target,
    Trigger
  }

  def definition do
    owner = Target.relative(:self)

    card = CardRef.relative(:chosen)

    retain =
      ChooseCards.new(
        owner,
        :hand,
        Quantity.literal(:count, 0),
        Quantity.resource(owner, :hand_count),
        CardRetention.new(owner, card),
        filter: CardFilter.negate(CardFilter.flag(:retain)),
        condition: Condition.negate(Condition.card_retention_granted(owner, card))
      )

    trigger = Trigger.new(:turn_end, retain, actor: owner)
    power = Power.new("retain_hand_selection", [trigger], duration: :end_turn)
    body = PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, 1))
    activation = Relic.active(body, max_per_combat: 1)
    Relic.new("BGRunic Pyramid", Power.new("BGRunic Pyramid", [], active: activation))
  end
end
