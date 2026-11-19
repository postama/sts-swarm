defmodule Spire.Content.BoardGame.Cards.FlashOfSteel do
  @moduledoc """
  Flash of Steel and upgrade; pinned BGColorless/BGFlashOfSteel.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/flash_of_steel.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGFlash of Steel", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFlash of Steel+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)]),
        Effect.draw(own, Quantity.literal(:count, 1))
      ]),
      options ++ [target: :enemy, destination: destination, rarity: :uncommon]
    )
  end
end
