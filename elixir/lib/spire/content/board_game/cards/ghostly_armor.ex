defmodule Spire.Content.BoardGame.Cards.GhostlyArmor do
  @moduledoc "GhostlyArmor and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, ChoosePlayer, Effect, Quantity, Target}
  def base, do: definition("BGGhostly Armor", 2, upgrade: upgraded())
  def upgraded, do: definition("BGGhostly Armor+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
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
      options ++ [ethereal: true, rarity: :uncommon, character: :ironclad]
    )
  end
end
