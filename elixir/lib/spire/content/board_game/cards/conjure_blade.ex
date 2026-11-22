defmodule Spire.Content.BoardGame.Cards.ConjureBlade do
  @moduledoc "Conjure Blade and upgrade; Python/imported chosen X, fresh printed check pending."
  alias Spire.{Card, CardCost, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.ConjureBlade
  def base, do: definition("BGConjureBlade", 1, upgrade: upgraded())
  def upgraded, do: definition("BGConjureBlade+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    amount =
      Quantity.add(
        Quantity.as(:count, Quantity.played_card(:x_energy)),
        Quantity.literal(:count, bonus)
      )

    body =
      PowerChange.new(:apply_power, Target.relative(:self), ConjureBlade.definition(), amount)

    Card.new(key, CardCost.x(), :power, body, options ++ [rarity: :rare, character: :watcher])
  end
end
