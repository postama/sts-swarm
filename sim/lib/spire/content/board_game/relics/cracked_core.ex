defmodule Spire.Content.BoardGame.Relics.CrackedCore do
  @moduledoc false
  alias Spire.{Orbs, Power, Relic, Target, Trigger}

  def definition do
    owner = Target.relative(:self)
    body = Orbs.channel(owner, :lightning)
    trigger = Trigger.new(:combat_start, body, actor: owner)
    Relic.new("BGCrackedCore", Power.new("BGCrackedCore", [trigger]))
  end
end
