defmodule Spire.Content.BoardGame.Relics.WristBlade do
  @moduledoc false
  alias Spire.{CardBonus, CardFilter, Condition, HitBonus, Power, Quantity, Relic}

  def definition do
    amount = Quantity.literal(:damage, 1)
    attack = CardBonus.new(CardFilter.kind(:attack), amount, cost_requirement: :fixed_zero)
    shiv = HitBonus.new(Condition.all([]), amount, applies_to: :shiv_token)
    power = Power.new("BGWristBlade", [], card_bonuses: [attack], hit_bonuses: [shiv])
    Relic.new("BGWristBlade", power)
  end
end
