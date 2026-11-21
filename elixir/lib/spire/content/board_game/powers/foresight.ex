defmodule Spire.Content.BoardGame.Powers.Foresight do
  @moduledoc "Before-draw Scry; printed-card verification pending."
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
