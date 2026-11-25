defmodule Spire.Content.BoardGame.Relics.Akabeko do
  @moduledoc false
  alias Spire.{Condition, HitBonus, Power, PowerChange, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    bonus = HitBonus.new(Condition.all([]), Quantity.literal(:damage, 1))
    power = Power.new("vigor_for_next_attack", [], hit_bonuses: [bonus], duration: :attack_end)
    apply_power = PowerChange.new(:apply_power, owner, power, Quantity.literal(:count, 1))
    active = Relic.active(apply_power, max_per_combat: 1)
    Relic.new("BGAkabeko", Power.new("BGAkabeko", [], active: active))
  end
end
