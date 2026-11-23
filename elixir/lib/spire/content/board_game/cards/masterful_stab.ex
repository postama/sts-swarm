defmodule Spire.Content.BoardGame.Cards.MasterfulStab do
  @moduledoc "Masterful Stab and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGMasterful Stab", 2, 2, upgrade: upgraded())
  def upgraded, do: definition("BGMasterful Stab+", 3, 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, changed_cost, options) do
    own = Target.relative(:self)

    lost_hp =
      Condition.compare(:gt, Quantity.combat_stat(own, :hp_lost), Quantity.literal(:hp, 0))

    cost =
      Quantity.conditional(
        lost_hp,
        Quantity.literal(:energy, changed_cost),
        Quantity.literal(:energy, 0)
      )

    Card.new(
      key,
      cost,
      :attack,
      Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :silent,
          printed_cost: Quantity.literal(:energy, 0)
        ]
    )
  end
end
