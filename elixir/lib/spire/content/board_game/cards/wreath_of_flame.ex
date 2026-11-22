defmodule Spire.Content.BoardGame.Cards.WreathOfFlame do
  @moduledoc "Wreath of Flame; imported lose-X text corrects Python's actual-gain expiry at the cap."
  alias Spire.{Card, CardCost, Condition, Deferred, Effect, Program, Quantity, Target, Trigger}
  def base, do: definition("BGWreathOfFlame", :exhaust, upgrade: upgraded())
  def upgraded, do: definition("BGWreathOfFlame+", :discard, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, destination, options) do
    own = Target.relative(:self)
    amount = Quantity.as(:strength, Quantity.played_card(:x_energy))
    expiry = Deferred.new(Trigger.new(:turn_end, Effect.lose_strength(own, amount), actor: own))

    body =
      Program.sequence([
        Effect.gain_strength(own, amount),
        Program.conditional(
          Condition.compare(:gt, amount, Quantity.literal(:strength, 0)),
          expiry
        )
      ])

    Card.new(
      key,
      CardCost.x(),
      :skill,
      body,
      options ++ [destination: destination, rarity: :uncommon, character: :watcher]
    )
  end
end
