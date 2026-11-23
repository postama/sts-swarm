defmodule Spire.Content.BoardGame.Cards.Havoc do
  @moduledoc "Havoc; imported draw/play/Exhaust text, fresh printed values pending."
  alias Spire.{Autoplay, Card, Quantity, Target}
  def base, do: definition("BGHavoc", 1, upgrade: upgraded())
  def upgraded, do: definition("BGHavoc+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    body = Autoplay.draw_one(Target.relative(:self), cleanup: :exhaust_unless_power)

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      body,
      options ++ [rarity: :common, character: :ironclad]
    )
  end
end
