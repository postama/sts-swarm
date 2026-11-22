defmodule Spire.Content.BoardGame.Cards.TalkToTheHand do
  @moduledoc "Talk to the Hand and upgrade; Python/imported repeated Block, fresh printed check pending."
  alias Spire.{Card, Effect, Program, Quantity, Target}
  def base, do: definition("BGTalkToTheHand", 2, upgrade: upgraded())
  def upgraded, do: definition("BGTalkToTheHand+", 3, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, damage, options) do
    own = Target.relative(:self)

    body =
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, damage)]),
        Program.repeat(
          Quantity.resource(own, :miracles),
          Effect.gain_card_block(own, Quantity.literal(:block, 1))
        )
      ])

    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :attack,
      body,
      options ++ [target: :enemy, rarity: :uncommon, character: :watcher]
    )
  end
end
