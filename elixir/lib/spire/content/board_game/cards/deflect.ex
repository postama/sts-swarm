defmodule Spire.Content.BoardGame.Cards.Deflect do
  @moduledoc """
  Deflect and upgrade; Python cards/deflect.py and pinned BGGreen/BGDeflect.java
  plus actions/BGGainBlockIfShivAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed checks and Block modifier ports remain pending.
  """
  alias Spire.{Card, Condition, Effect, Program, Quantity, Target}
  def base, do: definition("BGDeflect", 1, upgrade: upgraded())
  def upgraded, do: definition("BGDeflect+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)
    holding = Condition.compare(:gt, Quantity.resource(own, :shivs), Quantity.literal(:count, 0))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Program.conditional(holding, Effect.gain_block(own, Quantity.literal(:block, 1)))
      ]),
      options ++ [rarity: :common, character: :silent]
    )
  end
end
