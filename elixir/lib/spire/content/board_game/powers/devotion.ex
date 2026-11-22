defmodule Spire.Content.BoardGame.Powers.Devotion do
  @moduledoc "Devotion post-draw callback; Python/imported text, fresh printed check pending."
  alias Spire.{Effect, Power, Program, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Effect.gain_miracles(own, Quantity.literal(:count, 1)),
        Effect.draw(own, Quantity.literal(:count, 1))
      ])

    Power.new("BGDevotionPower", [Trigger.new(:turn_start, body, actor: own)])
  end
end
