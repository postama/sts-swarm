defmodule Spire.Content.BoardGame.Cards.TwinStrike do
  @moduledoc """
  Base printed Twin Strike: official rulebook v2.30 p.14 (cost 1, two 1-damage hits).
  Upgrade: pinned BGRed/BGTwinStrike.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9;
  independent printed upgrade verification remains pending.
  """
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGTwin Strike", 1, upgrade: upgraded())
  def upgraded, do: definition("BGTwin Strike+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, damage)],
        Quantity.literal(:count, 2)
      ),
      options ++ [target: :enemy, rarity: :common, character: :ironclad, contains_strike: true]
    )
  end
end
