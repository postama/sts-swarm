defmodule Spire.Content.BoardGame.Powers.DevaForm do
  @moduledoc "Post-draw turn-start Miracle grant; Python/imported text, fresh printed verification pending."
  alias Spire.{Effect, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    body = Effect.gain_miracles(own, Quantity.power(:stacks))
    Power.new("BGDevaFormPower", [Trigger.new(:turn_start, body, actor: own)])
  end
end
