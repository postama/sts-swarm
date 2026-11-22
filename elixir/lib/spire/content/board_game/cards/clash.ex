defmodule Spire.Content.BoardGame.Cards.Clash do
  @moduledoc "Clash and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGClash", 3, upgrade: upgraded())
  def upgraded, do: definition("BGClash+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, damage)
      ]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :ironclad,
          play_condition:
            Spire.Condition.compare(
              :eq,
              Quantity.card_count(
                Spire.Target.relative(:self),
                :hand,
                CardFilter.negate(CardFilter.kind(:attack))
              ),
              Quantity.literal(:count, 0)
            )
        ]
    )
  end
end
