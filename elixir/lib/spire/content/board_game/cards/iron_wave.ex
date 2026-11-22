defmodule Spire.Content.BoardGame.Cards.IronWave do
  @moduledoc "Iron Wave and upgrade with printed alternatives; Python/imported text, fresh printed check pending."
  alias Spire.{Card, ChooseOption, Effect, Program, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.{IronWaveSpear, IronWaveShield}

  def base do
    own = Target.relative(:self)

    Card.new(
      "BGIron Wave",
      Quantity.literal(:energy, 1),
      :attack,
      Program.sequence([
        Program.hits(own, [Target.relative(:target)], [Quantity.literal(:damage, 1)]),
        Effect.gain_card_block(own, Quantity.literal(:block, 1))
      ]),
      target: :enemy,
      upgrade: upgraded(),
      rarity: :common,
      character: :ironclad
    )
  end

  def upgraded do
    Card.new(
      "BGIron Wave+",
      Quantity.literal(:energy, 1),
      :attack,
      ChooseOption.new(Target.relative(:self), [
        IronWaveSpear.base().body,
        IronWaveShield.base().body
      ]),
      target: :enemy,
      rarity: :common,
      character: :ironclad
    )
  end

  def definitions, do: [base(), upgraded()]
end
