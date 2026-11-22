defmodule Spire.Content.BoardGame.Cards.Devotion do
  @moduledoc "Devotion and upgrade; Python/imported timed Power, fresh printed check pending."
  alias Spire.{Card, CardMove, CardRef, Quantity, Target, TimedPower}
  alias Spire.Content.BoardGame.Powers.Devotion
  def base, do: definition("BGDevotion", 3, upgrade: upgraded())
  def upgraded, do: definition("BGDevotion+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, rounds, options) do
    own = Target.relative(:self)

    body =
      TimedPower.new(
        own,
        Devotion.definition(),
        Quantity.literal(:count, rounds),
        CardMove.new(own, CardRef.relative(:source), :powers, :exhaust, :expiry)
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
