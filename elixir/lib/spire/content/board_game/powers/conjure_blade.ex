defmodule Spire.Content.BoardGame.Powers.ConjureBlade do
  @moduledoc "Conjure Blade starter Strike damage; Python/imported scope, fresh printed check pending."
  alias Spire.{CardBonus, CardFilter, Power, Quantity}

  def definition do
    Power.new("BGConjureBladePower", [],
      card_bonuses: [
        CardBonus.new(
          CardFilter.tag(:starter_strike),
          Quantity.as(:damage, Quantity.power(:stacks))
        )
      ]
    )
  end
end
