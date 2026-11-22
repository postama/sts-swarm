defmodule Spire.Content.BoardGame.Cards.Wish do
  @moduledoc "Wish and upgrade; Python/imported alternatives, fresh printed check pending."
  alias Spire.{Card, ChooseOption, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.{BecomeAlmighty, LiveForever, FameAndFortune}
  def base, do: definition("BGWish", false, upgrade: upgraded())
  def upgraded, do: definition("BGWish+", true, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, upgraded, options) do
    branches =
      for module <- [BecomeAlmighty, LiveForever, FameAndFortune] do
        if upgraded, do: module.upgraded().body, else: module.base().body
      end

    Card.new(
      key,
      Quantity.literal(:energy, 3),
      :skill,
      ChooseOption.new(Target.relative(:self), branches),
      options ++ [destination: :exhaust, rarity: :rare, character: :watcher]
    )
  end
end
