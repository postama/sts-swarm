defmodule Spire.Content.BoardGame.Cards.AllOutAttack do
  @moduledoc "All-Out Attack; recorded printed row correction and Python values; fresh printed check pending."
  alias Spire.{
    Card,
    CardMove,
    CardRef,
    ChooseCards,
    ChooseEnemy,
    EnemySelection,
    Program,
    Quantity,
    Target
  }

  def base, do: definition("BGAllOutAttack", 2, upgrade: upgraded())
  def upgraded, do: definition("BGAllOutAttack+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    hit =
      ChooseEnemy.new(
        own,
        :enemy_row,
        Program.hits(own, EnemySelection.row(Target.relative(:chosen_enemy)), [
          Quantity.literal(:damage, damage)
        ])
      )

    discard =
      ChooseCards.new(
        own,
        :hand,
        one,
        one,
        CardMove.new(own, CardRef.relative(:chosen), :hand, :discard, :manual_discard),
        timing: :simultaneous
      )

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([hit, discard]),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
