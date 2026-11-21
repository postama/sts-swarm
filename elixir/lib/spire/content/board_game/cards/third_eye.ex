defmodule Spire.Content.BoardGame.Cards.ThirdEye do
  @moduledoc """
  Third Eye and upgrade; Python cards/third_eye.py, imported localization and pinned
  BGPurple/BGThirdEye.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card inspection remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Scry, Target}
  def base, do: definition("BGThirdEye", 2, 3, upgrade: upgraded())
  def upgraded, do: definition("BGThirdEye+", 3, 5, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, scry, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        Effect.gain_block(own, Quantity.literal(:block, block)),
        Scry.new(own, Quantity.literal(:count, scry))
      ]),
      options ++ [rarity: :common, character: :watcher]
    )
  end
end
