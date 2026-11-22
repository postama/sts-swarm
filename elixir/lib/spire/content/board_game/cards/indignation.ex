defmodule Spire.Content.BoardGame.Cards.Indignation do
  @moduledoc "Indignation and upgrade (upgraded chosen-row targeting); printed-card verification pending."
  alias Spire.{
    Card,
    ChooseEnemy,
    Condition,
    Effect,
    EnemySelection,
    Program,
    Quantity,
    StanceChange,
    Target
  }

  def base, do: definition("BGIndignation", :enemy, upgrade: upgraded())
  def upgraded, do: definition("BGIndignation+", :enemy_row, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, scope, options) do
    own = Target.relative(:self)
    selected = Target.relative(:chosen_enemy)

    effect =
      if scope == :enemy,
        do: Effect.apply_vulnerable(selected, Quantity.literal(:vulnerable, 1)),
        else:
          Effect.apply_vulnerable(EnemySelection.row(selected), Quantity.literal(:vulnerable, 1))

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Program.conditional(
        Condition.stance_is(own, :wrath),
        ChooseEnemy.new(own, scope, effect),
        StanceChange.new(own, :wrath)
      ),
      options ++ [rarity: :uncommon, character: :watcher]
    )
  end
end
