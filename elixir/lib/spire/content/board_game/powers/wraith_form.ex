defmodule Spire.Content.BoardGame.Powers.WraithForm do
  @moduledoc "Wraith Form renewal; Python/imported text reference; fresh printed verification pending."
  alias Spire.{Power, PowerChange, Quantity, Target, Trigger}
  alias Spire.Content.BoardGame.Powers.InvinciblePlayer

  def definition do
    own = Target.relative(:self)

    body =
      PowerChange.new(
        :apply_power,
        own,
        InvinciblePlayer.definition(),
        Quantity.literal(:count, 1)
      )

    Power.new("BGWraithFormPower", [Trigger.new(:turn_start, body, actor: own)])
  end
end
