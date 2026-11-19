defmodule Spire.Content.BoardGame.Cards.Tactician do
  @moduledoc """
  Unplayable Tactician and upgrade; pinned BGGreen/BGTactician.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/tactician.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardMove, CardRef, Condition, Effect, Program, Quantity, Target, Trigger}
  def base, do: definition("BGTactician", 2, upgrade: upgraded())
  def upgraded, do: definition("BGTactician+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, energy, options) do
    own = Target.relative(:self)
    copy = CardRef.relative(:source)

    body =
      Program.sequence([
        Program.conditional(
          Condition.card_in(own, copy, :discard),
          CardMove.new(own, copy, :discard, :exhaust)
        ),
        Effect.gain_energy(own, Quantity.literal(:energy, energy))
      ])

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
          intrinsic: [Trigger.new(:manual_card_discarded, body)]
        ]
    )
  end
end
