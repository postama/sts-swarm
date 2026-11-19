defmodule Spire.Content.BoardGame.Cards.SignatureMove do
  @moduledoc """
  Signature Move and upgrade; pinned BGPurple/BGSignatureMove.java at
  6001b5c26cca103085d9cf36eb44b5f405c52cb9 and Python cards/signature_move.py.
  Independent printed checks remain pending.
  """
  alias Spire.{Card, CardFilter, Program, Quantity, Target}
  def base, do: definition("BGSignatureMove", 6, upgrade: upgraded())
  def upgraded, do: definition("BGSignatureMove+", 8, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 2),
      :attack,
      Program.hits(Target.relative(:self), [Target.relative(:target)], [
        Quantity.literal(:damage, damage)
      ]),
      options ++
        [
          target: :enemy,
          rarity: :uncommon,
          character: :watcher,
          other_hand_filter: CardFilter.negate(CardFilter.kind(:attack))
        ]
    )
  end
end
