defmodule Spire.Content.BoardGame.Cards.NoxiousFumes do
  @moduledoc "Noxious Fumes and upgrade; printed-card verification pending."
  alias Spire.{Card, PowerChange, Quantity, Target}
  alias Spire.Content.BoardGame.Powers.{NoxiousFumes, NoxiousFumesArea}
  def base, do: definition("BGNoxiousFumes", NoxiousFumes.definition(), upgrade: upgraded())
  def upgraded, do: definition("BGNoxiousFumes+", NoxiousFumesArea.definition(), [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, power, options) do
    Card.new(
      key,
      Quantity.literal(:energy, 1),
      :power,
      PowerChange.new(:apply_power, Target.relative(:self), power, Quantity.literal(:count, 1)),
      options ++ [rarity: :uncommon, character: :silent]
    )
  end
end
