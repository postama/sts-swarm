defmodule Spire.Content.BoardGame.Cards.BattleTrance do
  @moduledoc "Battle Trance and upgrade; printed-card verification pending."
  alias Spire.{Card, DrawControl, Effect, Program, Quantity, Target}
  def base, do: definition("BGBattle Trance", 3, upgrade: upgraded())
  def upgraded, do: definition("BGBattle Trance+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.draw(own, Quantity.literal(:count, count)),
        DrawControl.new(own, true)
      ]),
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
