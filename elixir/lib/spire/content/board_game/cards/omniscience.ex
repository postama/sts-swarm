defmodule Spire.Content.BoardGame.Cards.Omniscience do
  @moduledoc "Omniscience; Python costs and imported search/twice/Exhaust/then-shuffle text; fresh printed values pending."
  alias Spire.{
    Autoplay,
    Card,
    CardFilter,
    CardRef,
    ChooseCards,
    Program,
    Quantity,
    Shuffle,
    Target
  }

  def base, do: definition("BGOmniscience", 3, upgrade: upgraded())
  def upgraded, do: definition("BGOmniscience+", 2, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    own = Target.relative(:self)
    one = Quantity.literal(:count, 1)

    play =
      Autoplay.new(own, CardRef.relative(:chosen), :draw,
        copies: 1,
        cleanup: :exhaust_after_play,
        on_skip: :discard
      )

    body =
      ChooseCards.new(own, :draw, one, one, play,
        filter: CardFilter.replay_eligible(),
        after_selection: Program.sequence([Program.reaction_checkpoint(), Shuffle.new(own)])
      )

    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      body,
      options ++ [character: :watcher, rarity: :rare, destination: :exhaust]
    )
  end
end
