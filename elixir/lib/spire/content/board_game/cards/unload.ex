defmodule Spire.Content.BoardGame.Cards.Unload do
  @moduledoc "Unload and upgrade; printed-card verification pending."
  alias Spire.{Card, ChooseEnemy, Program, Quantity, Shivs, Target}
  def base, do: definition("BGUnload", 1, upgrade: upgraded())
  def upgraded, do: definition("BGUnload+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, bonus, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 2)]),
        Program.snapshot(
          Quantity.resource(own, :shivs),
          Program.repeat(
            Quantity.saved(:count),
            ChooseEnemy.new(
              own,
              :enemy,
              Shivs.use(own, Target.relative(:chosen_enemy), Quantity.literal(:damage, bonus))
            )
          )
        )
      ]),
      options ++ [target: :enemy, rarity: :rare, character: :silent]
    )
  end
end
