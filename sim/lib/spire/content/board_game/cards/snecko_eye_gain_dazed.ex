defmodule Spire.Content.BoardGame.Cards.SneckoEyeGainDazed do
  @moduledoc "Snecko Eye gain-Daze option body."
  alias Spire.{Card, CardSupply, Quantity, Target}
  alias Spire.Content.BoardGame.Cards.Dazed

  def base do
    Card.new(
      "BGSneckoEyeGainDazed",
      Quantity.literal(:energy, 0),
      :status,
      CardSupply.new(Target.relative(:self), Dazed.base(), Quantity.literal(:count, 1)),
      rarity: :special,
      playable: false
    )
  end

  def definitions, do: [base()]
end
