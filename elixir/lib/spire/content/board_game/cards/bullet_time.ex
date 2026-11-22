defmodule Spire.Content.BoardGame.Cards.BulletTime do
  @moduledoc "Bullet Time and upgrade; Python reference, printed text and returned-copy interpretation pending."
  alias Spire.{Card, CardCostGrant, DrawControl, Program, Quantity, Target}
  def base, do: definition("BGBulletTime", 3, upgrade: upgraded())
  def upgraded, do: definition("BGBulletTime+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      Program.sequence([DrawControl.new(own, true), CardCostGrant.hand(own)]),
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
