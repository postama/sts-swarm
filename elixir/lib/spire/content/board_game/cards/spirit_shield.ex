defmodule Spire.Content.BoardGame.Cards.SpiritShield do
  @moduledoc """
  Spirit Shield and upgrade; Python cards/spirit_shield.py and pinned
  BGPurple/BGSpiritShield.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGSpiritShield", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGSpiritShield+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    body =
      Program.repeat(
        Quantity.resource(own, :hand_count),
        Effect.gain_block(own, Quantity.literal(:block, 1))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [destination: destination, rarity: :rare, character: :watcher]
    )
  end
end
