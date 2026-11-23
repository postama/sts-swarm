defmodule Spire.Content.BoardGame.Cards.Protect do
  @moduledoc "Protect and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}
  def base, do: definition("BGProtect", 3, upgrade: upgraded())
  def upgraded, do: definition("BGProtect+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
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
      options ++ [retain: true, rarity: :common, character: :watcher]
    )
  end
end
