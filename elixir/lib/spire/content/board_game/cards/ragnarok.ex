defmodule Spire.Content.BoardGame.Cards.Ragnarok do
  @moduledoc "Ragnarok and upgrade; Python/imported distinct targets, official grouped modifiers; fresh printed check pending."
  alias Spire.{Card, Quantity, SelectedHits, Target}
  def base, do: definition("BGRagnarok", 5, upgrade: upgraded())
  def upgraded, do: definition("BGRagnarok+", 6, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    body =
      SelectedHits.new(
        Target.relative(:self),
        Target.relative(:target),
        List.duplicate(Quantity.literal(:damage, 1), count)
      )

    Card.new(
      key,
      Quantity.literal(:energy, 3),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :rare, character: :watcher]
    )
  end
end
