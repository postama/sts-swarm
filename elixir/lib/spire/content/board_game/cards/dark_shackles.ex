defmodule Spire.Content.BoardGame.Cards.DarkShackles do
  @moduledoc "Dark Shackles; Python/imported per-attacker Block, fresh printed values pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGDarkShackles", 2, upgrade: upgraded())
  def upgraded, do: definition("BGDarkShackles+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, block, options) do
    body =
      Program.repeat(
        Quantity.shared(:attacking_enemy_count),
        Effect.gain_card_block(Target.relative(:self), Quantity.literal(:block, block))
      )

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :skill,
      body,
      options ++ [destination: :exhaust, rarity: :uncommon]
    )
  end
end
