defmodule Spire.Content.BoardGame.Cards.Worship do
  @moduledoc "Worship and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Miracles, CardCost}
  def base, do: definition("BGWorship", 0, upgrade: upgraded())
  def upgraded, do: definition("BGWorship+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      CardCost.x(),
      :skill,
      Miracles.card_gain(
        own,
        Quantity.add(
          Quantity.literal(:count, 1),
          Quantity.as(:count, Quantity.played_card(:x_energy))
        )
      ),
      options ++
        [rarity: :uncommon, character: :watcher, retain: amount == 1, destination: :exhaust]
    )
  end
end
