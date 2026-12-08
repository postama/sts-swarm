defmodule Spire.Content.BoardGame.Potions.BlockPotion do
  @moduledoc false
  alias Spire.{ChoosePlayer, Effect, Potion, Quantity, Target}

  def definition do
    self = Target.relative(:self)
    recipient = Target.relative(:chosen_player)
    effect = Effect.gain_block(recipient, Quantity.literal(:block, 2))
    Potion.new("BGBlock Potion", body: ChoosePlayer.new(self, effect, auto_single: true))
  end
end
