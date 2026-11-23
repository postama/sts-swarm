defmodule Spire.Content.BoardGame.Powers.Mayhem do
  @moduledoc "Once-per-turn sequential draw/play; source fallback convention, fresh printed check pending."
  alias Spire.{Autoplay, Power, Program, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    one = Program.sequence([Autoplay.draw_one(own), Program.reaction_checkpoint()])
    body = Program.repeat(Quantity.power(:stacks), one)
    ability = Trigger.new(:turn_end, body, actor: own, max_per_turn: 1)
    Power.new("BGMayhemPower", [], active: ability)
  end
end
