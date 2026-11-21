defmodule Spire.Content.BoardGame.Cards.Weave do
  @moduledoc """
  Weave and upgrade; Python cards/weave.py, imported replacement text and pinned
  BGPurple/BGWeave.java at 6001b5c26cca103085d9cf36eb44b5f405c52cb9.
  No-play handling follows the repository's recorded rule correction; fresh printed inspection is pending.
  """
  alias Spire.{Autoplay, Card, CardRef, Program, Quantity, Target}
  def base, do: definition("BGWeave", 1, 5, upgrade: upgraded())
  def upgraded, do: definition("BGWeave+", 2, 6, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, bonus, options) do
    own = Target.relative(:self)
    hit = fn amount -> Program.hits(own, [Target.relative(:target)], [amount]) end
    normal = Quantity.literal(:damage, damage)
    boosted = Quantity.add(normal, Quantity.literal(:damage, bonus))

    Card.new(
      key,
      Quantity.literal(:energy, 0),
      :attack,
      hit.(normal),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :watcher,
          on_scry_discard:
            Autoplay.new(own, CardRef.relative(:source), :scry, body: hit.(boosted))
        ]
    )
  end
end
