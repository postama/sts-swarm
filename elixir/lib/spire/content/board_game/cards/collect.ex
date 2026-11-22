defmodule Spire.Content.BoardGame.Cards.Collect do
  @moduledoc "Collect and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Miracles}
  def base, do: definition("BGCollect", 2, upgrade: upgraded())
  def upgraded, do: definition("BGCollect+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Miracles.card_gain(own, Quantity.literal(:count, amount)),
      options ++ [rarity: :common, character: :watcher, destination: :exhaust]
    )
  end
end
