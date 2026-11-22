defmodule Spire.Content.BoardGame.Cards.Vault do
  @moduledoc "Vault and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Quantity, Target, CardFilter, Effect, Program}
  def base, do: definition("BGVault", 3, upgrade: upgraded())
  def upgraded, do: definition("BGVault+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, amount),
      :skill,
      Program.sequence([
        Program.transfer_all(own, :hand, :discard, :manual_discard,
          filter: CardFilter.negate(CardFilter.flag(:retain)),
          order_by: :energy_desc
        ),
        Effect.draw(own, Quantity.literal(:count, 5)),
        Effect.gain_energy(own, Quantity.literal(:energy, 3))
      ]),
      options ++ [destination: :exhaust, rarity: :rare, character: :watcher]
    )
  end
end
