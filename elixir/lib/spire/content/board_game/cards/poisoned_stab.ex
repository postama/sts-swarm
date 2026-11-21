defmodule Spire.Content.BoardGame.Cards.PoisonedStab do
  @moduledoc """
  Poisoned Stab and upgrade; Python cards/poisoned_stab.py and pinned
  BGGreen/BGPoisonedStab.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGPoisonedStab", 1, upgrade: upgraded())
  def upgraded, do: definition("BGPoisonedStab+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, tokens, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [target], [Quantity.literal(:damage, 1)]),
        Effect.apply_poison(target, Quantity.literal(:poison, tokens))
      ]),
      options ++ [target: :enemy, destination: :exhaust, rarity: :common, character: :silent]
    )
  end
end
