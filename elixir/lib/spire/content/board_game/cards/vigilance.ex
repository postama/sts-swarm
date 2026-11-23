defmodule Spire.Content.BoardGame.Cards.Vigilance do
  @moduledoc "Vigilance and upgrade with a selected Block recipient; printed-card verification pending."
  alias Spire.{Card, ChoosePlayer, Effect, Program, Quantity, StanceChange, Target}
  def base, do: definition("BGVigilance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGVigilance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        ChoosePlayer.new(
          own,
          Effect.gain_block(
            Target.relative(:chosen_player),
            Quantity.add(
              Quantity.literal(:block, block),
              Quantity.resource(own, :card_block_bonus)
            )
          ),
          auto_single: true
        ),
        StanceChange.new(own, :calm)
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :skill,
      body,
      options ++ [rarity: :basic, character: :watcher]
    )
  end
end
