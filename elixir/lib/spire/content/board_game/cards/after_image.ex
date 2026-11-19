defmodule Spire.Content.BoardGame.Cards.AfterImage do
  @moduledoc """
  After Image card and upgrade; pinned BGGreen/BGAfterImage.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/after_image.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.AfterImage, as: Ability
  def base, do: definition("BGAfterImage", 1, upgrade: upgraded())
  def upgraded, do: definition("BGAfterImage+", 0, [])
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
