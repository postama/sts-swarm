defmodule Spire.Content.BoardGame.Cards.Swivel do
  @moduledoc "Swivel and upgrade; Python/imported text reference, solo recipient and fresh printed checks pending."
  alias Spire.{Card, Effect, PowerChange, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.FreeAttack, as: Ability
  def base, do: definition("BGSwivel", 2, upgrade: upgraded())
  def upgraded, do: definition("BGSwivel+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Program.sequence([
        Effect.gain_card_block(own, Quantity.literal(:block, block)),
        PowerChange.new(:apply_power, own, Ability.definition(), Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
