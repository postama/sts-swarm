defmodule Spire.Content.BoardGame.Cards.FlyingSleeves do
  @moduledoc "Flying Sleeves and upgrade; printed-card verification pending."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGFlyingSleeves", 2, upgrade: upgraded())
  def upgraded, do: definition("BGFlyingSleeves+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, count, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        Target.relative(:self),
        [Target.relative(:target)],
        [Quantity.literal(:damage, 1)],
        Quantity.literal(:count, count)
      ),
      options ++ [target: :enemy, retain: true, rarity: :common, character: :watcher]
    )
  end
end
