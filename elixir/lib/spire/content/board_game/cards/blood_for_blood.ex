defmodule Spire.Content.BoardGame.Cards.BloodForBlood do
  @moduledoc "Blood for Blood and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Program, Quantity, Target}
  def base, do: definition("BGBlood for Blood", 1, upgrade: upgraded())
  def upgraded, do: definition("BGBlood for Blood+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, changed_cost, options) do
    own = Target.relative(:self)

    lost_hp =
      Condition.compare(:gt, Quantity.combat_stat(own, :hp_lost), Quantity.literal(:hp, 0))

    cost =
      Quantity.conditional(
        lost_hp,
        Quantity.literal(:energy, changed_cost),
        Quantity.literal(:energy, 3)
      )

    Card.new(
      key,
      cost,
      :attack,
      Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 4)]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :ironclad,
          printed_cost: Quantity.literal(:energy, 3)
        ]
    )
  end
end
