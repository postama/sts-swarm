defmodule Spire.Content.BoardGame.Relics.DuVuDoll do
  @moduledoc false
  alias Spire.{CardFilter, Power, Program, Quantity, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Program.temporary_strength(owner, Quantity.literal(:strength, 1))
    trigger = Trigger.new(:card_drawn, body, actor: owner, card_filter: CardFilter.kind(:curse))
    Relic.new("BGDu-Vu Doll", Power.new("BGDu-Vu Doll", [trigger]))
  end
end
