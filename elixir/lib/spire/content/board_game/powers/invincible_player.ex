defmodule Spire.Content.BoardGame.Powers.InvinciblePlayer do
  @moduledoc "One total HP loss through this round; Python/imported text, fresh printed check pending."
  alias Spire.{HpLossCap, Power, Quantity}

  def definition do
    Power.new("BGIntangible", [],
      max_stacks: 1,
      duration: :next_turn,
      hp_loss_cap: HpLossCap.new(Quantity.literal(:hp, 1))
    )
  end
end
