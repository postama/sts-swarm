defmodule Spire.Content.BoardGame.Cards.Entrench do
  @moduledoc """
  Entrench and upgrade; Python cards/entrench.py and pinned BGRed/BGEntrench.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9. Rulebook v2.30 p.24 supplies the Block cap.
  External DoubleYourBlockAction and independent printed-card checks remain pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGEntrench", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGEntrench+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.gain_block(own, Quantity.resource(own, :block)),
      options ++ [destination: destination, rarity: :uncommon, character: :ironclad]
    )
  end
end
