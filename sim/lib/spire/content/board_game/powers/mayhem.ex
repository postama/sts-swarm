defmodule Spire.Content.BoardGame.Powers.Mayhem do
  @moduledoc "Start-of-turn sequential draw and free play."
  alias Spire.{Autoplay, Condition, Power, Program, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)

    living =
      Condition.compare(:gt, Quantity.shared(:living_enemy_count), Quantity.literal(:count, 0))

    one = Program.sequence([Autoplay.draw_one(own), Program.reaction_checkpoint()])
    body = Program.repeat(Quantity.power(:stacks), one)

    Power.new("BGMayhemPower", [
      Trigger.new(:turn_start, body, actor: own, condition: living, resolution_condition: living)
    ])
  end
end
