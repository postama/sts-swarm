defmodule Spire.Content.BoardGame.Cards.Weave do
  @moduledoc "Weave and upgrade; printed-card verification pending."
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
