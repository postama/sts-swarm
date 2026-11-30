defmodule Spire.Content.BoardGame.Cards.Duality2Damage do
  @moduledoc "Duality2Damage; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Effect, Target, ChooseEnemy}

  def base do
    Card.new(
      "BGDuality2Damage",
      Quantity.literal(:energy, 0),
      :status,
      ChooseEnemy.new(
        Target.relative(:self),
        :enemy,
        Effect.damage_from(
          Target.relative(:self),
          Target.relative(:chosen_enemy),
          Quantity.literal(:damage, 2)
        )
      ),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
