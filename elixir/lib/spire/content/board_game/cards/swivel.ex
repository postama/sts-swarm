defmodule Spire.Content.BoardGame.Cards.Swivel do
  @moduledoc "Swivel and upgrade; Python/imported text reference, upgraded player recipient; fresh printed check pending."
  alias Spire.{Card, ChoosePlayer, Effect, PowerChange, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.FreeAttack, as: Ability
  def base, do: definition("BGSwivel", 2, false, upgrade: upgraded())
  def upgraded, do: definition("BGSwivel+", 3, true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, any_player, options) do
    own = Target.relative(:self)

    grant =
      if any_player do
        ChoosePlayer.new(
          own,
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.literal(:block, block),
              Quantity.resource(own, :card_block_bonus)
            )
          ),
          auto_single: true
        )
      else
        Effect.gain_card_block(own, Quantity.literal(:block, block))
      end

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Program.sequence([
        grant,
        PowerChange.new(:apply_power, own, Ability.definition(), Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
