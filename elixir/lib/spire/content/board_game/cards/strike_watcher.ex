defmodule Spire.Content.BoardGame.Cards.StrikeWatcher do
  @moduledoc "Watcher Strike and upgrade; Python/imported text reference, fresh printed check pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGStrike_W", 1, upgrade: upgraded())
  def upgraded, do: definition("BGStrike_W+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, amount)
      ]),
      options ++
        [
          target: :enemy,
          contains_strike: true,
          tags: [:starter_strike],
          rarity: :basic,
          character: :watcher
        ]
    )
  end
end
