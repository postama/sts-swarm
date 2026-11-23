defmodule Spire.Content.BoardGame.Cards.Establishment do
  @moduledoc "Establishment and upgrade; Python/imported text, fresh printed values pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.Establishment

  def base, do: definition("BGEstablishment", 1, upgrade: upgraded())
  def upgraded, do: definition("BGEstablishment+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, stacks, options) do
    body =
      PowerChange.new(
        :apply_power,
        Target.relative(:self),
        Establishment.definition(),
        Quantity.literal(:count, stacks)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :power,
      body,
      options ++ [rarity: :rare, character: :watcher]
    )
  end
end
