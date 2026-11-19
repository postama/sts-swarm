defmodule Spire.Content.BoardGame.Cards.MasterOfStrategy do
  @moduledoc """
  Master of Strategy and upgrade; pinned BGColorless/BGMasterOfStrategy.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/master_of_strategy.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGMaster of Strategy", 3, upgrade: upgraded())
  def upgraded, do: definition("BGMaster of Strategy+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options),
    do:
      Card.new(
        key,
        Quantity.literal(:energy, 0),
        :skill,
        Effect.draw(Target.relative(:self), Quantity.literal(:count, count)),
        options ++ [destination: :exhaust, rarity: :rare]
      )
end
