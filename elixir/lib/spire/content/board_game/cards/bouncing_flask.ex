defmodule Spire.Content.BoardGame.Cards.BouncingFlask do
  @moduledoc "Bouncing Flask and upgrade; printed-card verification pending."
  alias Spire.{Card, ChooseEnemy, Effect, Program, Quantity, Target}
  def base, do: definition("BGBouncingFlask", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBouncingFlask+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, placements, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      Program.repeat(
        Quantity.literal(:count, placements),
        ChooseEnemy.new(
          Target.relative(:self),
          :enemy,
          Effect.apply_poison(Target.relative(:chosen_enemy), Quantity.literal(:poison, 1))
        )
      ),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
