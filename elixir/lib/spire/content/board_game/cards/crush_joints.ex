defmodule Spire.Content.BoardGame.Cards.CrushJoints do
  @moduledoc "Crush Joints and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGCrushJoints", 1, upgrade: upgraded())
  def upgraded, do: definition("BGCrushJoints+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    body =
      Program.sequence([
        Program.hits(own, [target], [Quantity.literal(:damage, damage)]),
        Program.conditional(
          Condition.stance_is(own, :wrath),
          Effect.apply_vulnerable(target, Quantity.literal(:vulnerable, 1))
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
