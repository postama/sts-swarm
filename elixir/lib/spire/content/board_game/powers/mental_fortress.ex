defmodule Spire.Content.BoardGame.Powers.MentalFortress do
  @moduledoc """
  Mental Fortress's stance-change Block from Python cards/mental_fortress.py and pinned
  BGPurple/BGMentalFortress.java/localization at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Java delegates to external MentalFortressPower, which was not inspected. Printed-card checks remain pending.
  """
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("MentalFortressPower", [
      Trigger.new(
        :stance_changed,
        Effect.gain_block(own, Quantity.as(:block, Quantity.power(:stacks))),
        actor: own
      )
    ])
  end
end
