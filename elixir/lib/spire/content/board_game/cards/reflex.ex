defmodule Spire.Content.BoardGame.Cards.Reflex do
  @moduledoc """
  Unplayable Reflex and upgrade; pinned BGGreen/BGReflex.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/reflex.py.
  Independent printed base/upgrade verification remains pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target, Trigger}
  def base, do: definition("BGReflex", 2, upgrade: upgraded())
  def upgraded, do: definition("BGReflex+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      Program.sequence([]),
      options ++
        [
          playable: false,
          rarity: :uncommon,
          character: :silent,
          intrinsic: [
            Trigger.new(
              :manual_card_discarded,
              Effect.draw(Target.relative(:self), Quantity.literal(:count, count))
            )
          ]
        ]
    )
  end
end
