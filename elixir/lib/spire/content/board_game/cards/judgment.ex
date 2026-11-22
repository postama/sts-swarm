defmodule Spire.Content.BoardGame.Cards.Judgment do
  @moduledoc "Judgment and upgrade; Python/imported threshold and flags, fresh printed check pending."
  alias Spire.{Card, Effect, Quantity, Target}
  def base, do: definition("BGJudgment", 7, ethereal: true, upgrade: upgraded())
  def upgraded, do: definition("BGJudgment+", 8, retain: true)
  def definitions, do: [base(), upgraded()]

  defp definition(key, threshold, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :skill,
      Effect.defeat_if_hp_at_most(Target.relative(:target), Quantity.literal(:hp, threshold)),
      options ++ [target: :enemy, rarity: :rare, character: :watcher]
    )
  end
end
