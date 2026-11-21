defmodule Spire.Content.BoardGame.Powers.Foresight do
  @moduledoc """
  Before-draw Scry; Python powers/foresight.py, imported card localization and pinned
  BGForesightPower.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Explicit before-draw timing follows the card text; fresh printed inspection remains pending.
  """
  alias Spire.{Power, Quantity, Scry, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    Power.new("BGForesightPower", [
      Trigger.new(
        :turn_start_before_draw,
        Scry.new(own, Quantity.power(:stacks)),
        actor: own
      )
    ])
  end
end
