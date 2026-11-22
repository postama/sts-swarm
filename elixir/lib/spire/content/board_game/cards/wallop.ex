defmodule Spire.Content.BoardGame.Cards.Wallop do
  @moduledoc "Wallop and upgrade; printed-card verification pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGWallop", 2, upgrade: upgraded())
  def upgraded, do: definition("BGWallop+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)
    enemy = Target.relative(:target)
    hp_lost = Quantity.subtract(Quantity.saved(:hp), Quantity.resource(enemy, :hp))

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.snapshot(
        Quantity.resource(enemy, :hp),
        Program.sequence([
          Program.hits(own, [enemy], [Quantity.literal(:damage, damage)]),
          Effect.gain_card_block(own, Quantity.as(:block, hp_lost))
        ])
      ),
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
