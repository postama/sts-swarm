defmodule Spire.Content.BoardGame.Cards.SneakyStrike do
  @moduledoc "Sneaky Strike and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGSneakyStrike", 3, upgrade: upgraded())
  def upgraded, do: definition("BGSneakyStrike+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    discarded =
      Condition.compare(
        :gt,
        Quantity.turn_stat(own, :manual_discards),
        Quantity.literal(:count, 0)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Program.conditional(discarded, Effect.gain_energy(own, Quantity.literal(:energy, 2)))
      ]),
      options ++ [target: :enemy, rarity: :common, character: :silent, contains_strike: true]
    )
  end
end
