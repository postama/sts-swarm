defmodule Spire.Content.BoardGame.Cards.Flex do
  @moduledoc """
  Flex and upgrade; pinned BGRed/BGFlex.java and actions/GainTemporaryStrengthIfNotCappedAction.java
  at 6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/flex.py.
  Printed checks and delegated LoseStrengthPower implementation inspection remain pending.
  """
  alias Spire.{Card, Condition, Deferred, Effect, Program, Quantity, Target, Trigger}
  def base, do: definition("BGFlex", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGFlex+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)
    strength = Quantity.resource(own, :strength)
    saved = Quantity.saved(:strength)
    gained = Quantity.subtract(strength, saved)

    expiration =
      Deferred.new(Trigger.new(:turn_end, Effect.lose_strength(own, saved), actor: own))

    body =
      Program.snapshot(
        strength,
        Program.sequence([
          Effect.gain_strength(own, Quantity.literal(:strength, 1)),
          Program.snapshot(
            gained,
            Program.conditional(
              Condition.compare(:gt, saved, Quantity.literal(:strength, 0)),
              expiration
            )
          )
        ])
      )

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      body,
      options ++ [destination: destination, rarity: :common, character: :ironclad]
    )
  end
end
