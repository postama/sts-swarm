defmodule Spire.Content.BoardGame.Relics.Akabeko do
  @moduledoc false
  alias Spire.{Power, Program, Quantity, Relic, Target}

  def definition do
    owner = Target.relative(:self)
    body = Program.temporary_strength(owner, Quantity.literal(:strength, 1), :attack_played)
    active = Relic.active(body, max_per_combat: 1)
    Relic.new("BGAkabeko", Power.new("BGAkabeko", [], active: active))
  end
end
