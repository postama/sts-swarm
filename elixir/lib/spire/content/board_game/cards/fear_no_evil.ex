defmodule Spire.Content.BoardGame.Cards.FearNoEvil do
  @moduledoc "Fear no Evil and upgrade; printed-card verification pending."
  alias Spire.{Card, Condition, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGFearNoEvil", 2, upgrade: upgraded())
  def upgraded, do: definition("BGFearNoEvil+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Program.conditional(Condition.stance_is(own, :wrath), StanceChange.new(own, :calm))
      ]),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
