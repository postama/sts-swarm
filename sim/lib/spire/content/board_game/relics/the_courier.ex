defmodule Spire.Content.BoardGame.Relics.TheCourier do
  @moduledoc false
  alias Spire.{Power, Relic, RunItemEffect, RunItemHandoff, Target}

  def definition do
    owner = Target.relative(:self)
    request = RunItemHandoff.new(owner, RunItemEffect.new(:courier))
    activation = Relic.active(request, max_per_combat: 1)
    Relic.new("BGTheCourier", Power.new("BGTheCourier", [], active: activation))
  end
end
