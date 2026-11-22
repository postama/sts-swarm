defmodule Spire.Content.BoardGame.Cards.Brilliance do
  @moduledoc "Brilliance and upgrade; Python/imported text reference, printed checks and surplus provenance pending."
  alias Spire.{Card, Quantity, Target, Program}
  def base, do: definition("BGBrilliance", 2, upgrade: upgraded())
  def upgraded, do: definition("BGBrilliance+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, amount, options) do
    own = Target.relative(:self)

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      Program.hits(
        own,
        [Target.relative(:target)],
        [Quantity.literal(:damage, amount)],
        Quantity.resource(own, :miracles)
      ),
      options ++ [rarity: :rare, character: :watcher, target: :enemy]
    )
  end
end
