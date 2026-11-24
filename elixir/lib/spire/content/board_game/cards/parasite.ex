defmodule Spire.Content.BoardGame.Cards.Parasite do
  @moduledoc "Parasite; removal penalty is definition data, with Run execution outside this port."
  alias Spire.{Card, Effect, Program, Quantity, Target}

  def base do
    Card.new("BGParasite", Quantity.literal(:energy, 0), :curse, Program.sequence([]),
      rarity: :curse,
      playable: false,
      on_master_deck_remove: Effect.lose_hp(Target.relative(:self), Quantity.literal(:hp, 2))
    )
  end

  def definitions, do: [base()]
end
