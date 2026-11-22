defmodule Spire.Content.BoardGame.Cards.CarveReality do
  @moduledoc "Carve Reality and upgrade; Python/imported optional distinct targets, fresh printed check pending."
  alias Spire.{Card, ChooseEnemy, Program, Quantity, Target}
  def base, do: definition("BGCarveReality", 3, upgrade: upgraded())
  def upgraded, do: definition("BGCarveReality+", 4, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    first = Target.relative(:target)
    amount = Quantity.literal(:damage, damage)
    one = Program.hits(own, [first], [amount])
    two = Program.hits(own, [first, Target.relative(:chosen_enemy)], [amount])
    body = ChooseEnemy.new(own, :enemy, two, optional: true, exclude: [first], if_none: one)

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
