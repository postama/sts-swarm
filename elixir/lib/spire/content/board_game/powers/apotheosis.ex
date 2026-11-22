defmodule Spire.Content.BoardGame.Powers.Apotheosis do
  @moduledoc "Starter Strike/Defend effectiveness; Python/imported scope, fresh printed check pending."
  alias Spire.{CardBonus, CardFilter, Power, Quantity}

  def definition do
    Power.new("BGApotheosisPower", [],
      card_bonuses: [
        CardBonus.new(
          CardFilter.tag(:starter_strike),
          Quantity.as(:damage, Quantity.power(:stacks))
        ),
        CardBonus.new(
          CardFilter.tag(:starter_defend),
          Quantity.as(:block, Quantity.power(:stacks))
        )
      ]
    )
  end
end
