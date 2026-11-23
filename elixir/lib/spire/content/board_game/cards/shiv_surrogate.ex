defmodule Spire.Content.BoardGame.Cards.ShivSurrogate do
  @moduledoc "Source debug/reference Shiv definitions; physical token play is a separate non-card lifecycle."
  alias Spire.{Card, Program, Quantity, Target}
  def base, do: definition("BGShivSurrogate", 1, upgrade: upgraded())
  def upgraded, do: definition("BGShivSurrogate+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, damage)
      ]),
      options ++
        [
          target: :enemy,
          destination: :exhaust,
          tags: [:shiv],
          copyable: false,
          copyable_by_history: true
        ]
    )
  end
end
