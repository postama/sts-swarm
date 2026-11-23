defmodule Spire.Content.BoardGame.Cards.VoidCard do
  @moduledoc "VoidCard; Python/imported text, fresh printed verification pending."
  alias Spire.{Card, Quantity, Program, Effect, Target, Condition, CardMove, CardRef}

  def base do
    Card.new("BGVoidCard", Quantity.literal(:energy, 1), :status, Program.sequence([]),
      rarity: :common,
      destination: :exhaust,
      exhaust_destination: :supply,
      tags: [:board_game_status],
      on_draw:
        Program.conditional(
          Condition.compare(
            :gte,
            Quantity.resource(Target.relative(:self), :energy),
            Quantity.literal(:energy, 1)
          ),
          Program.sequence([
            Effect.spend_energy(Target.relative(:self), Quantity.literal(:energy, 1)),
            CardMove.new(Target.relative(:self), CardRef.relative(:source), :hand, :exhaust)
          ])
        )
    )
  end

  def definitions, do: [base()]
end
