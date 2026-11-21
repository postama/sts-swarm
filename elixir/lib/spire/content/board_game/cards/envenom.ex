defmodule Spire.Content.BoardGame.Cards.Envenom do
  @moduledoc """
  Envenom and cost upgrade; Python cards/envenom.py and pinned BGGreen/BGEnvenom.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Fresh printed checks remain pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Envenom, as: Ability
  def base, do: definition("BGEnvenom", 3, upgrade: upgraded())
  def upgraded, do: definition("BGEnvenom+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :power,
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Ability.definition(),
        Quantity.literal(:count, 1)
      ),
      options ++ [rarity: :rare, character: :silent]
    )
  end
end
