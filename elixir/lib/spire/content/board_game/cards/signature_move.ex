defmodule Spire.Content.BoardGame.Cards.SignatureMove do
  @moduledoc "Signature Move and upgrade; printed-card verification pending."
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGSignatureMove", 6, upgrade: upgraded())
  def upgraded, do: definition("BGSignatureMove+", 8, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, damage)
      ]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :watcher,
          play_condition:
            Spire.Condition.compare(
              :eq,
              Quantity.card_count(Spire.Target.relative(:self), :hand, CardFilter.kind(:attack)),
              Quantity.conditional(
                Spire.Condition.card_in(
                  Spire.Target.relative(:self),
                  Spire.CardRef.relative(:source),
                  :hand
                ),
                Quantity.literal(:count, 1),
                Quantity.literal(:count, 0)
              )
            )
        ]
    )
  end
end
