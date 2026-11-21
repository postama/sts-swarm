defmodule Spire.Content.BoardGame.Cards.Meditate do
  @moduledoc "Meditate and upgrade; printed-card verification pending."
  alias Spire.{
    Card,
    CardMove,
    CardRef,
    CardRetention,
    ChooseCards,
    PowerChange,
    Program,
    Quantity,
    StanceChange,
    Target
  }

  alias Spire.Content.BoardGame.Powers.Conclusion
  def base, do: definition("BGMeditate", 1, upgrade: upgraded())
  def upgraded, do: definition("BGMeditate+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    own = Target.relative(:self)
    chosen = CardRef.relative(:chosen)
    number = Quantity.literal(:count, count)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.sequence([
        ChooseCards.new(
          own,
          :discard,
          number,
          number,
          Program.sequence([
            CardMove.new(own, chosen, :discard, :hand),
            CardRetention.new(own, chosen)
          ])
        ),
        StanceChange.new(own, :calm),
        PowerChange.new(:apply_power, own, Conclusion.definition(), Quantity.literal(:count, 1))
      ]),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
