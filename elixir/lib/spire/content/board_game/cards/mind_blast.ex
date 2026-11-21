defmodule Spire.Content.BoardGame.Cards.MindBlast do
  @moduledoc "Mind Blast and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGMind Blast", 0, upgrade: upgraded())
  def upgraded, do: definition("BGMind Blast+", 1, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, extra, options) do
    own = Target.relative(:self)

    damage =
      Quantity.add(
        Quantity.as(:damage, Quantity.resource(own, :hand_count)),
        Quantity.literal(:damage, extra)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(own, [Target.relative(:target)], [damage]),
      options ++ [target: :enemy, rarity: :uncommon]
    )
  end
end
