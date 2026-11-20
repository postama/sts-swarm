defmodule Spire.Content.BoardGame.Cards.Indignation do
  @moduledoc """
  Indignation and upgrade; Python cards/indignation.py and pinned BGPurple/BGIndignation.java
  plus actions/BGIndignationAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  The repository's printed-rule record corrects Java's upgraded all-enemy behavior to one chosen row.
  A new independent physical-card inspection remains pending.
  """
  alias Spire.{
    Card,
    ChooseEnemy,
    Condition,
    Effect,
    EnemyEffect,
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
          EnemyEffect.new(
            EnemySelection.row(selected),
            :apply_vulnerable,
            Quantity.literal(:vulnerable, 1)
          )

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
