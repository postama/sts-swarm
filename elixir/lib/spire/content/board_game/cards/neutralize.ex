defmodule Spire.Content.BoardGame.Cards.Neutralize do
  @moduledoc "Neutralize and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGNeutralize", 1, upgrade: upgraded())
  def upgraded, do: definition("BGNeutralize+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.sequence([
        Program.hits(Target.relative(:self), [target], [Quantity.literal(:damage, damage)]),
        Effect.apply_weak(target, Quantity.literal(:weak, 1))
      ]),
      options ++ [target: :enemy, rarity: :basic, character: :silent]
    )
  end
end
