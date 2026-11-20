defmodule Spire.Content.BoardGame.Cards.Rage do
  @moduledoc """
  Rage and upgrade; Python cards/rage.py, pinned BGRed/BGRage.java and
  actions/BGRageAction.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  Independent printed-card checks remain pending.
  """
  alias Spire.{Card, CardFilter, Effect, Program, Quantity, Target}
  def base, do: definition("BGRage", 1, upgrade: upgraded())
  def upgraded, do: definition("BGRage+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)

    body =
      Program.snapshot_card_count(
        own,
        :hand,
        CardFilter.kind(:attack),
        Program.repeat(
          Quantity.saved(:count),
          Effect.gain_block(own, Quantity.literal(:block, 1))
        )
      )

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      body,
      options ++ [rarity: :uncommon, character: :ironclad]
    )
  end
end
