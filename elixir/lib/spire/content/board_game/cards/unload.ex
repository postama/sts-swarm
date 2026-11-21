defmodule Spire.Content.BoardGame.Cards.Unload do
  @moduledoc """
  Unload and upgrade; Python cards/unload.py and pinned BGGreen/BGUnload.java
  plus actions/BGUnloadAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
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
