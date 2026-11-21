defmodule Spire.Content.BoardGame.Cards.Tranquility do
  @moduledoc "Tranquility and upgrade (stance rules per rulebook v2.30 p.17); printed-card verification pending."
  alias Spire.{Card, Quantity, StanceChange, Target}
  def base, do: definition("BGTranquility", 1, upgrade: upgraded())
  def upgraded, do: definition("BGTranquility+", 0, [])
  def definitions, do: [base(), upgraded()]

  defp definition(key, cost, options) do
    Card.new(
      key,
      Quantity.literal(:energy, cost),
      :skill,
      StanceChange.new(Target.relative(:self), :calm),
      options ++ [retain: true, destination: :exhaust, rarity: :common, character: :watcher]
    )
  end
end
