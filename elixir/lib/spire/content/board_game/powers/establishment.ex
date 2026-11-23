defmodule Spire.Content.BoardGame.Powers.Establishment do
  @moduledoc "Retained-copy discount at start of turn; Python/imported text, fresh printed check pending."
  alias Spire.{CardCostGrant, Power, Quantity, Target, Trigger}

  def definition do
    own = Target.relative(:self)
    body = CardCostGrant.discount_retained(own, Quantity.as(:energy, Quantity.power(:stacks)))
    Power.new("BGEstablishmentPower", [Trigger.new(:turn_start, body, actor: own)])
  end
end
