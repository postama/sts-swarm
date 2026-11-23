defmodule Spire.Content.BoardGame.Cards.GoodInstincts do
  @moduledoc "GoodInstincts and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}
  def base, do: definition("BGGood Instincts", 1, upgrade: upgraded())
  def upgraded, do: definition("BGGood Instincts+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      ChoosePlayer.new(
        Target.relative(:self),
        Effect.gain_block(
          Target.relative(:chosen_player),
          Quantity.add(
            Quantity.literal(:block, amount),
            Quantity.resource(Target.relative(:self), :card_block_bonus)
          )
        ),
        auto_single: true
      ),
      options ++ [rarity: :uncommon]
    )
  end
end
