defmodule Spire.Content.BoardGame.Cards.Footwork do
  @moduledoc "Footwork and upgrade; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Dexterity
  def base, do: definition("BGFootwork", false, upgrade: upgraded())
  def upgraded, do: definition("BGFootwork+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, retain, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Dexterity.definition(),
        Quantity.literal(:count, 1)
      ),
      options ++ [retain: retain, rarity: :uncommon, character: :silent]
    )
  end
end
