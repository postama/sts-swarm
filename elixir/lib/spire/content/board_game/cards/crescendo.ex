defmodule Spire.Content.BoardGame.Cards.Crescendo do
  @moduledoc "Crescendo and upgrade (stance rules per rulebook v2.30 p.17); printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGCrescendo", false, upgrade: upgraded())
  def upgraded, do: definition("BGCrescendo+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, upgraded, options) do
    own = Target.relative(:self)
    entry = StanceChange.new(own, :wrath)

    body =
      if upgraded,
        do: Program.sequence([entry, Effect.draw(own, Quantity.literal(:count, 1))]),
        else: entry

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      body,
      options ++ [retain: true, destination: :exhaust, rarity: :common, character: :watcher]
    )
  end
end
