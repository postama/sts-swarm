defmodule Spire.Content.BoardGame.Cards.InnerPeace do
  @moduledoc "Inner Peace and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGInnerPeace", 3, upgrade: upgraded())
  def upgraded, do: definition("BGInnerPeace+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, draw, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.conditional(
        Condition.stance_is(own, :calm),
        Effect.draw(own, Quantity.literal(:count, draw)),
        StanceChange.new(own, :calm)
      ),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
