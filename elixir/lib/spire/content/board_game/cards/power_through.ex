defmodule Spire.Content.BoardGame.Cards.PowerThrough do
  @moduledoc "Power Through and upgrade with the imported any-player Block recipient."
  alias Spire.{Card, CardSupply, ChoosePlayer, Effect, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed
  def base, do: definition("BGPower Through", 3, upgrade: upgraded())
  def upgraded, do: definition("BGPower Through+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    grant =
      Effect.gain_block(
        Target.relative(:chosen_player),
        Quantity.add(Quantity.literal(:block, block), Quantity.resource(own, :card_block_bonus))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        ChoosePlayer.new(own, grant),
        CardSupply.new(own, Dazed.base(), Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
