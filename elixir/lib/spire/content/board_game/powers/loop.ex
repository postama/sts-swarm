defmodule Spire.Content.BoardGame.Powers.Loop do
  @moduledoc false
  alias Spire.{Orbs, Power, Program, Quantity, Target, Trigger}

  def definition, do: power("BGLoopPower", 1)
  def upgraded, do: power("BGLoopPower+", 2)

  defp power(key, times) do
    owner = Target.relative(:self)
    proc = Orbs.repeat_passive(owner, Quantity.literal(:count, times))
    body = Program.repeat(Quantity.power(:stacks), proc)
    Power.new(key, [Trigger.new(:turn_end, body, actor: owner)])
  end
end
