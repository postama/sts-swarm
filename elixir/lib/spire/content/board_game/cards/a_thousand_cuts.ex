defmodule Spire.Content.BoardGame.Cards.AThousandCuts do
  @moduledoc "A Thousand Cuts and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.AThousandCuts, as: Ability
  def base, do: definition("BGAThousandCuts", 5, upgrade: upgraded())
  def upgraded, do: definition("BGAThousandCuts+", 7, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, stacks)
      ),
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
