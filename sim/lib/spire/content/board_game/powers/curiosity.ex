defmodule Spire.Content.BoardGame.Powers.Curiosity do
  @moduledoc "Each hit increases by the number of Powers in play for its victim."
  alias Spire.{Condition, HitBonus, Power, Quantity, Target}

  def definition do
    amount = Quantity.as(:damage, Quantity.resource(Target.relative(:target), :power_count))
    bonus = HitBonus.new(Condition.all([]), amount, binding: :target)
    Power.new("BGCuriosityPower", [], max_stacks: 1, hit_bonuses: [bonus])
  end
end
