defmodule Spire.Content.BoardGame.Powers.TheBomb do
  @moduledoc "The Bomb's delayed non-Attack damage to all enemies; fresh printed check pending."
  alias Spire.{Effect, EnemySelection, Power, Quantity, Target, Trigger}
  def definition, do: definition("BGTheBomb:10", 10)
  def upgraded, do: definition("BGTheBomb:12", 12)
  def definitions, do: [definition(), upgraded()]

  defp definition(key, damage) do
    body =
      Effect.damage_from(
        Target.relative(:self),
        EnemySelection.all(),
        Quantity.literal(:damage, damage)
      )

    Power.new(key, [Trigger.new(:turn_end, body, actor: Target.relative(:self))])
  end
end
