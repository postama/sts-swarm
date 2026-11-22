defmodule Spire.Content.BoardGame.Cards.DeusExMachina do
  @moduledoc "DeusExMachina and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Miracles}
  def base, do: definition("BGDeusExMachina", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDeusExMachina+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Miracles.card_gain(own, Quantity.literal(:count, amount)),
      options ++ [rarity: :rare, character: :watcher, destination: :exhaust]
    )
  end
end
