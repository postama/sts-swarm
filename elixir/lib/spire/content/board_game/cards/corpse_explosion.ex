defmodule Spire.Content.BoardGame.Cards.CorpseExplosion do
  @moduledoc "Corpse Explosion; Python Poison/damage and imported physical attachment text, fresh printed values pending."
  alias Spire.{Card, CardAttachment, CardRef, Effect, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.CorpseExplosion, as: Ability
  def base, do: definition("BGCorpseExplosion", 2, 6, upgrade: upgraded())
  def upgraded, do: definition("BGCorpseExplosion+", 3, 10, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, poison, damage, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    body =
      Program.sequence([
        Effect.apply_poison(target, Quantity.literal(:poison, poison)),
        CardAttachment.new(
          own,
          CardRef.relative(:source),
          target,
          Ability.definition(),
          Quantity.literal(:damage, damage)
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [target: :enemy, rarity: :rare, character: :silent]
    )
  end
end
