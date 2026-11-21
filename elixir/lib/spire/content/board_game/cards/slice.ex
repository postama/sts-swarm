defmodule Spire.Content.BoardGame.Cards.Slice do
  @moduledoc "Slice and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGSlice", 1, upgrade: upgraded())
  def upgraded, do: definition("BGSlice+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, base_damage, options) do
    own = Target.relative(:self)
    holding = Condition.compare(:gt, Quantity.resource(own, :shivs), Quantity.literal(:count, 0))

    bonus =
      Quantity.conditional(holding, Quantity.literal(:damage, 1), Quantity.literal(:damage, 0))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(own, [Target.relative(:target)], [
        Quantity.add(Quantity.literal(:damage, base_damage), bonus)
      ]),
      options ++ [target: :enemy, rarity: :common, character: :silent]
    )
  end
end
