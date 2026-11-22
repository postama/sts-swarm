defmodule Spire.Content.BoardGame.Cards.Apotheosis do
  @moduledoc "Apotheosis and upgrade; Python/imported persistent Power, fresh printed check pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Apotheosis
  def base, do: definition("BGApotheosis", 2, upgrade: upgraded())
  def upgraded, do: definition("BGApotheosis+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Apotheosis.definition(),
        Quantity.literal(:count, 1)
      )

    Card.new(key, Quantity.literal(:energy, cost), :power, body, options ++ [rarity: :rare])
  end
end
