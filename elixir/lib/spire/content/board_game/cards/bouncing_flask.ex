defmodule Spire.Content.BoardGame.Cards.BouncingFlask do
  @moduledoc """
  Bouncing Flask and upgrade; Python cards/bouncing_flask.py and pinned card/action
  Java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Printed verification remains pending.
  """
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
