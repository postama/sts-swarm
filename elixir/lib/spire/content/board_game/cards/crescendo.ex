defmodule Spire.Content.BoardGame.Cards.Crescendo do
  @moduledoc """
  Crescendo and upgrade; Python cards/crescendo.py and pinned
  BGPurple/BGCrescendo.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending; shared stance rules follow rulebook v2.30 p.17.
  """
  alias Spire.{Card, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGCrescendo", false, upgrade: upgraded())
  def upgraded, do: definition("BGCrescendo+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, upgraded, options) do
    own = Target.relative(:self)
    entry = StanceChange.new(own, :wrath)

    body =
      if upgraded,
        do: Program.sequence([entry, Effect.draw(own, Quantity.literal(:count, 1))]),
        else: entry

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      body,
      options ++ [retain: true, destination: :exhaust, rarity: :common, character: :watcher]
    )
  end
end
