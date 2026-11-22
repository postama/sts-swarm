defmodule Spire.Content.BoardGame.Cards.Backstab do
  @moduledoc "Backstab and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target, Condition}
  def base, do: definition("BGBackstab", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBackstab+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)
    target = Target.relative(:target)

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(own, [target], [
        Quantity.add(
          Quantity.literal(:damage, amount),
          Quantity.conditional(
            Condition.compare(
              :eq,
              Quantity.resource(target, :hp),
              Quantity.resource(target, :max_hp)
            ),
            Quantity.literal(:damage, 2),
            Quantity.literal(:damage, 0)
          )
        )
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :silent, destination: :exhaust]
    )
  end
end
