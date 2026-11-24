defmodule Spire.Content.BoardGame.Powers.EchoForm do
  @moduledoc false
  alias Spire.{CardFilter, CardPlayRule, Power, PowerChange, Quantity, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    eligible = CardFilter.any([CardFilter.kind(:attack), CardFilter.kind(:skill)])

    repeat =
      Power.new("EchoFormRepeat", [],
        duration: :end_turn,
        card_rules: [CardPlayRule.new(eligible, copies: 1, consume: 1)]
      )

    body = PowerChange.new(:apply_power, owner, repeat, Quantity.power(:stacks))

    Power.new("BoardGame:BGEchoFormPower", [Trigger.new(:turn_start, body, actor: owner)],
      trigger_resolution: :per_stack
    )
  end
end
